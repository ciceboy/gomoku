import Foundation

/// 中国象棋 AI（简单 / 中等 / 困难 / 大师 / 无敌 五档）
///
/// 结构：子力价值 + 修正方向的位置价值表 + 机动性 + 将帅安全，
/// 搜索：迭代加深 + negamax + α-β 剪枝 + 静态搜索(quiescence) + 将军延伸，
/// 排序：吃子 MVV-LVA + 杀手着法 + 历史启发。
/// 各档按真实搜索深度与思考时间拉开差距，高档会认真推演而不是抢速度。
enum XiangqiAI {

    fileprivate static let mateScore = 1_000_000
    fileprivate static let inf = Int.max / 8

    // MARK: - 对外入口

    static func bestMove(for side: XiangqiSide, on board: XiangqiBoard, difficulty: AIDifficulty) -> XiangqiMove? {
        let moves = board.legalMoves(for: side)
        guard !moves.isEmpty else { return nil }

        // 简单档：较大概率随手，但不会放过「直接吃将」这类一步必胜
        if difficulty == .easy {
            if let win = moves.first(where: { $0.captured?.type == .general }) { return win }
            if Int.random(in: 0..<10) < 6 { return moves.randomElement() }
            return moves.max { capturePriority($0) < capturePriority($1) } ?? moves[0]
        }

        // 思考时间与深度：高档认真思考（后台线程执行，界面不卡）
        let config: (depth: Int, time: TimeInterval)
        switch difficulty {
        case .easy:        config = (1, 0.05)
        case .medium:      config = (2, 0.35)
        case .hard:        config = (4, 0.90)
        case .master:      config = (6, 1.60)
        case .grandmaster: config = (8, 2.80)
        }
        let searcher = Searcher(board: board, side: side, maxDepth: config.depth, timeLimit: config.time)
        return searcher.search() ?? moves[0]
    }

    /// 吃子优先级（供排序与低档选着）
    fileprivate static func capturePriority(_ m: XiangqiMove) -> Int {
        guard let cap = m.captured else { return 0 }
        var score = cap.type.value * 16 - m.piece.type.value
        if m.piece.type == .soldier && cap.type.value >= 400 { score += 200 }
        return score
    }

    // MARK: - 搜索器

    private final class Searcher {
        private var board: XiangqiBoard
        private let rootSide: XiangqiSide
        private let maxDepth: Int
        private let deadline: Date
        private let maxPly: Int
        private var nodes = 0
        private var aborted = false
        private var history: [Int]
        private var killers: [[XiangqiMove]]

        init(board: XiangqiBoard, side: XiangqiSide, maxDepth: Int, timeLimit: TimeInterval) {
            self.board = board
            self.rootSide = side
            self.maxDepth = maxDepth
            self.deadline = Date().addingTimeInterval(timeLimit)
            self.maxPly = maxDepth * 2 + 8
            self.history = Array(repeating: 0, count: 90 * 90)
            self.killers = Array(repeating: [], count: 80)
        }

        private func timeUp() -> Bool {
            if aborted { return true }
            nodes += 1
            if nodes & 255 == 0, Date() > deadline { aborted = true }
            return aborted
        }

        func search() -> XiangqiMove? {
            let rootMoves = board.legalMovesInPlace(for: rootSide)
            guard !rootMoves.isEmpty else { return nil }
            var scored: [(XiangqiMove, Int)] = rootMoves
                .sorted { XiangqiAI.capturePriority($0) > XiangqiAI.capturePriority($1) }
                .map { ($0, 0) }
            var best = scored[0].0

            for depth in 1...max(maxDepth, 1) {
                var alpha = -XiangqiAI.inf
                var localBest = best
                var localScore = -XiangqiAI.inf
                var iteration: [(XiangqiMove, Int)] = []
                for (m, _) in scored {
                    if timeUp() { break }
                    board.applyForced(m)
                    let score = -negamax(depth: depth - 1, alpha: -XiangqiAI.inf, beta: -alpha, ply: 1)
                    board.undo()
                    if aborted { break }
                    iteration.append((m, score))
                    if score > localScore {
                        localScore = score
                        localBest = m
                    }
                    if score > alpha { alpha = score }
                }
                if aborted { break }
                best = localBest
                iteration.sort { $0.1 > $1.1 }
                scored = iteration
                // 已经算出必胜杀棋，无需继续加深
                if localScore >= XiangqiAI.mateScore - 200 { break }
            }
            return best
        }

        private func negamax(depth: Int, alpha: Int, beta: Int, ply: Int) -> Int {
            if timeUp() { return 0 }
            let side = board.currentTurn
            if board.generalPosition(for: side) == nil {
                return -(XiangqiAI.mateScore - ply)
            }
            let inCheck = board.isInCheck(side: side)
            // 被将军时延伸一层，避免漏算必须应将的强制着法
            var extendedDepth = depth
            if inCheck { extendedDepth += 1 }
            if extendedDepth <= 0 {
                return quiesce(alpha: alpha, beta: beta, ply: ply, qDepth: 0)
            }
            if ply >= maxPly {
                return XiangqiAI.evaluate(board, for: side)
            }
            var moves = board.legalMovesInPlace(for: side)
            if moves.isEmpty {
                return -(XiangqiAI.mateScore - ply)
            }
            moves.sort { moveScore($0, ply: ply) > moveScore($1, ply: ply) }
            var best = -XiangqiAI.inf
            var a = alpha
            for m in moves {
                if timeUp() { break }
                board.applyForced(m)
                let score = -negamax(depth: extendedDepth - 1, alpha: -beta, beta: -a, ply: ply + 1)
                board.undo()
                if aborted { break }
                if score > best { best = score }
                if best > a { a = best }
                if a >= beta {
                    if m.captured == nil {
                        recordKiller(m, ply: ply)
                        recordHistory(m, depth: depth)
                    }
                    break
                }
            }
            return aborted ? 0 : best
        }

        /// 静态搜索：只延伸吃子（被将军时搜全部应将着法），消除「吃一半」的水平线效应
        private func quiesce(alpha: Int, beta: Int, ply: Int, qDepth: Int) -> Int {
            if timeUp() { return 0 }
            let side = board.currentTurn
            let inCheck = board.isInCheck(side: side)
            if inCheck {
                if qDepth > 6 || ply >= maxPly {
                    return XiangqiAI.evaluate(board, for: side)
                }
                var moves = board.legalMovesInPlace(for: side)
                if moves.isEmpty { return -(XiangqiAI.mateScore - ply) }
                moves.sort { moveScore($0, ply: ply) > moveScore($1, ply: ply) }
                var best = -XiangqiAI.inf
                var a = alpha
                for m in moves {
                    if timeUp() { break }
                    board.applyForced(m)
                    let score = -quiesce(alpha: -beta, beta: -a, ply: ply + 1, qDepth: qDepth + 1)
                    board.undo()
                    if aborted { break }
                    if score > best { best = score }
                    if best > a { a = best }
                    if a >= beta { break }
                }
                return aborted ? 0 : best
            }
            let standPat = XiangqiAI.evaluate(board, for: side)
            if qDepth >= 4 || ply >= maxPly { return standPat }
            if standPat >= beta { return standPat }
            var best = standPat
            var a = max(alpha, standPat)
            var caps = board.legalCaptureMovesInPlace(for: side)
            if caps.isEmpty { return best }
            caps.sort { XiangqiAI.capturePriority($0) > XiangqiAI.capturePriority($1) }
            for m in caps {
                if timeUp() { break }
                // delta 剪枝：白赚一个子也追不上当前分数时直接跳过
                if let cap = m.captured, standPat + cap.type.value + 200 <= a { continue }
                board.applyForced(m)
                let score = -quiesce(alpha: -beta, beta: -a, ply: ply + 1, qDepth: qDepth + 1)
                board.undo()
                if aborted { break }
                if score > best { best = score }
                if best > a { a = best }
                if a >= beta { break }
            }
            return best
        }

        // MARK: 着法排序

        private func moveKey(_ m: XiangqiMove) -> Int {
            ((m.fromRow * 9 + m.fromCol) * 90) + (m.toRow * 9 + m.toCol)
        }

        private func sameMove(_ a: XiangqiMove, _ b: XiangqiMove) -> Bool {
            a.fromRow == b.fromRow && a.fromCol == b.fromCol && a.toRow == b.toRow && a.toCol == b.toCol
        }

        private func moveScore(_ m: XiangqiMove, ply: Int) -> Int {
            if let cap = m.captured {
                return 100_000 + cap.type.value * 16 - m.piece.type.value
            }
            var score = min(history[moveKey(m)], 40_000)
            if ply < killers.count {
                for k in killers[ply] where sameMove(k, m) {
                    score += 60_000
                    break
                }
            }
            return score
        }

        private func recordKiller(_ m: XiangqiMove, ply: Int) {
            guard ply >= 0, ply < killers.count else { return }
            var list = killers[ply].filter { !sameMove($0, m) }
            list.insert(m, at: 0)
            if list.count > 2 { list.removeLast(list.count - 2) }
            killers[ply] = list
        }

        private func recordHistory(_ m: XiangqiMove, depth: Int) {
            let k = moveKey(m)
            let d = max(depth, 1)
            history[k] = min(history[k] + d * d * 4, 100_000)
        }
    }

    // MARK: - 评估

    /// 从 side 视角评估局面：子力 + 位置价值表 + 机动性 + 将帅安全
    fileprivate static func evaluate(_ board: XiangqiBoard, for side: XiangqiSide) -> Int {
        var ownMaterial = 0
        var oppMaterial = 0
        var ownMobility = 0
        var oppMobility = 0
        var ownGuards = 0
        var oppGuards = 0
        var ownHeavy = 0
        var oppHeavy = 0

        for r in 0..<XiangqiBoard.rows {
            for c in 0..<XiangqiBoard.cols {
                guard let p = board.piece(at: r, col: c) else { continue }
                let value = p.type.value + positionBonus(p.type, row: r, col: c, side: p.side)
                let mobility = mobilityCount(board, row: r, col: c, type: p.type)
                let isGuard = p.type == .advisor || p.type == .elephant
                let isHeavy = p.type == .chariot || p.type == .cannon
                if p.side == side {
                    ownMaterial += value
                    ownMobility += mobility
                    if isGuard { ownGuards += 1 }
                    if isHeavy { ownHeavy += 1 }
                } else {
                    oppMaterial += value
                    oppMobility += mobility
                    if isGuard { oppGuards += 1 }
                    if isHeavy { oppHeavy += 1 }
                }
            }
        }
        // 将帅安全：仕相完整更稳，对方车炮越多威胁越大
        let ownSafety = ownGuards * 14 - oppHeavy * 8
        let oppSafety = oppGuards * 14 - ownHeavy * 8
        return (ownMaterial - oppMaterial)
            + (ownMobility - oppMobility) * 2
            + (ownSafety - oppSafety)
    }

    private static func mobilityCount(_ board: XiangqiBoard, row: Int, col: Int, type: XiangqiPieceType) -> Int {
        switch type {
        case .chariot, .horse, .cannon:
            return board.pseudoLegalMoves(from: XiangqiCoord(row: row, col: col)).count
        default:
            return 0
        }
    }

    /// 位置价值表：fwd = 距己方底线的推进步数（0 己方底线 … 9 对方底线），center = 0(边)…4(中路)
    private static func positionBonus(_ type: XiangqiPieceType, row: Int, col: Int, side: XiangqiSide) -> Int {
        let fwd = side == .red ? (9 - row) : row
        let center = 4 - abs(col - 4)
        switch type {
        case .soldier:
            if fwd <= 4 { return fwd * 5 }              // 未过河：鼓励前推
            let advanced = fwd - 4
            return 70 + advanced * 12 + center * 6      // 过河兵：越深越值钱，中路兵更强
        case .horse:
            return center * 10 + min(fwd, 8) * 4        // 马喜中路、喜向前活跃
        case .cannon:
            return center * 8 + min(fwd, 8) * 3
        case .chariot:
            return center * 4 + min(fwd, 8) * 5 + ((col == 0 || col == 8) ? 4 : 0)
        case .elephant, .advisor:
            return (col == 4) ? 6 : 0
        case .general:
            return (col == 4) ? 4 : 0
        }
    }
}

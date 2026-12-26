import Foundation

/// 中国象棋 AI（简单 / 中等 / 困难 / 大师 / 无敌 五档）
///
/// 结构：子力价值 + 位置价值表(PST) + 机动性评估，
/// negamax + α-β 剪枝 + 迭代加深 + MVV-LVA 着法排序 + 时间预算。
/// 各档按搜索深度与时间预算真正拉开差距；高档还能识别将死与必吃子。
enum XiangqiAI {

    private static let inf = Int.max / 8

    private final class SearchContext {
        let deadline: Date
        var nodes = 0
        var aborted = false
        init(timeLimit: TimeInterval) { deadline = Date().addingTimeInterval(timeLimit) }
        @inline(__always) func check() -> Bool {
            nodes += 1
            if nodes & 127 == 0, Date() > deadline { aborted = true }
            return aborted
        }
    }

    // MARK: - 对外入口

    static func bestMove(for side: XiangqiSide, on board: XiangqiBoard, difficulty: AIDifficulty) -> XiangqiMove? {
        let moves = board.legalMoves(for: side)
        guard !moves.isEmpty else { return nil }

        // 简单档：较大概率随机，但不会漏掉「直接吃将」这类一步必胜
        if difficulty == .easy {
            for m in moves where m.captured?.type == .general { return m }
            if Int.random(in: 0..<10) < 6 { return moves.randomElement() }
            return ordered(moves).first
        }

        let config: (maxDepth: Int, timeLimit: TimeInterval)
        switch difficulty {
        case .easy:         config = (1, 0.05)
        case .medium:       config = (2, 0.12)
        case .hard:         config = (3, 0.30)
        case .master:       config = (4, 0.70)
        case .grandmaster:  config = (6, 1.40)
        }
        let ctx = SearchContext(timeLimit: config.timeLimit)
        var best = ordered(moves).first
        // 迭代加深：从 1 层到 maxDepth，超时则保留上一层结果
        for depth in 1...config.maxDepth {
            if ctx.check() || ctx.aborted { break }
            var alpha = -inf
            var localBest: XiangqiMove?
            var localScore = -inf
            for m in ordered(moves) {
                if ctx.aborted { break }
                var after = board
                after.applyForced(m)
                let score = -negamax(after, depth: depth - 1, alpha: -inf, beta: -alpha, ctx: ctx)
                if score > localScore { localScore = score; localBest = m }
                if localScore > alpha { alpha = localScore }
            }
            if let lb = localBest, !ctx.aborted { best = lb }
            if ctx.aborted { break }
        }
        return best
    }

    // MARK: - 搜索

    private static func negamax(
        _ board: XiangqiBoard, depth: Int, alpha: Int, beta: Int, ctx: SearchContext
    ) -> Int {
        if ctx.check() { return 0 }
        let side = board.currentTurn
        let moves = board.legalMoves(for: side)
        // 将死 / 困毙：越早将死越优
        if moves.isEmpty {
            return -1_000_000 - depth * 100
        }
        if depth <= 0 {
            return evaluate(board, for: side)
        }
        var best = -inf
        var a = alpha
        for m in ordered(moves) {
            if ctx.aborted { break }
            var after = board
            after.applyForced(m)
            let score = -negamax(after, depth: depth - 1, alpha: -beta, beta: -a, ctx: ctx)
            if score > best { best = score }
            if best > a { a = best }
            if a >= beta { break }
        }
        return best
    }

    /// MVV-LVA：优先尝试吃子价值高、发起棋子价值低的走法，提升剪枝效率
    private static func ordered(_ moves: [XiangqiMove]) -> [XiangqiMove] {
        moves.sorted { a, b in
            let sa = (a.captured?.type.value ?? 0) * 10 - a.piece.type.value / 100
            let sb = (b.captured?.type.value ?? 0) * 10 - b.piece.type.value / 100
            if sa != sb { return sa > sb }
            if a.fromRow != b.fromRow { return a.fromRow < b.fromRow }
            return a.fromCol < b.fromCol
        }
    }

    // MARK: - 评估

    /// 从 side 视角评估局面：子力 + 位置价值表 + 机动性 + 将帅安全
    private static func evaluate(_ board: XiangqiBoard, for side: XiangqiSide) -> Int {
        var score = 0
        var mobility = 0
        for r in 0..<XiangqiBoard.rows {
            for c in 0..<XiangqiBoard.cols {
                guard let p = board.piece(at: r, col: c) else { continue }
                let sign = (p.side == side) ? 1 : -1
                let base = p.type.value
                let pos = positionBonus(p.type, row: r, col: c, side: p.side)
                score += sign * (base + pos)
                // 车/马/炮的机动性
                if p.type == .chariot || p.type == .horse || p.type == .cannon {
                    mobility += sign * board.pseudoLegalMoves(from: XiangqiCoord(row: r, col: c)).count
                }
            }
        }
        return score + mobility * 2
    }

    /// 位置价值表：红方视角（row 0 为敌方底线，row 9 为己方底线），黑方按行镜像
    private static func positionBonus(
        _ type: XiangqiPieceType, row: Int, col: Int, side: XiangqiSide
    ) -> Int {
        let r = side == .red ? (9 - row) : row   // 归一到「己方底线 = 9，前方 = 0」
        switch type {
        case .soldier:
            // 过河（r <= 4）后越靠近敌方底线越值钱，中路兵更重要
            let advance = max(0, 6 - r) * 12
            let center = (3...5).contains(col) ? 10 : 0
            return advance + center
        case .horse:
            // 中心与河界马活跃
            let center = 6 - abs(col - 4)
            let forward = max(0, 7 - r) * 4
            return center * 4 + forward
        case .cannon:
            let center = (2...6).contains(col) ? 12 : 0
            let forward = max(0, 7 - r) * 3
            return center + forward
        case .chariot:
            let open = (col == 0 || col == 8) ? 6 : 10
            let forward = max(0, 7 - r) * 3
            return open + forward
        case .elephant, .advisor:
            return (col == 4) ? 6 : 0
        case .general:
            // 将帅居中略稳，不轻易出宫
            return (col == 4) ? 4 : 0
        }
    }
}

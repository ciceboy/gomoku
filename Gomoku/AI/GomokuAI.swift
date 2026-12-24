import Foundation

/// 五子棋 AI（简单 / 中等 / 困难 三档）
enum GomokuAI {

    // MARK: - 对外入口

    /// 为指定棋子计算最佳落点
    static func bestMove(for stone: Stone, on board: Board, difficulty: AIDifficulty) -> BoardCoord? {
        let candidates = candidateCells(on: board)
        guard !candidates.isEmpty else { return nil }

        switch difficulty {
        case .easy:
            return easyMove(for: stone, on: board, candidates: candidates)

        case .medium:
            return bestScoredMove(for: stone, on: board, candidates: candidates)

        case .hard:
            return hardMove(for: stone, on: board, candidates: candidates)

        case .master:
            return masterMove(for: stone, on: board, candidates: candidates)

        case .grandmaster:
            return grandmasterMove(for: stone, on: board, candidates: candidates)
        }
    }

    // MARK: - 候选点

    /// 只考虑已有棋子周围 2 格内的空点；空盘时取中心
    private static func candidateCells(on board: Board) -> [BoardCoord] {
        if board.moves.isEmpty {
            let c = Board.size / 2
            return [BoardCoord(row: c, col: c)]
        }
        var set = Set<BoardCoord>()
        for move in board.moves {
            for dr in -2...2 {
                for dc in -2...2 {
                    let r = move.row + dr, c = move.col + dc
                    if r >= 0, r < Board.size, c >= 0, c < Board.size, board.isEmpty(r, c) {
                        set.insert(BoardCoord(row: r, col: c))
                    }
                }
            }
        }
        return Array(set)
    }

    // MARK: - 简单

    /// 能赢就赢、必须堵就堵，其余在候选点里随机（留出失误空间）
    private static func easyMove(for stone: Stone, on board: Board, candidates: [BoardCoord]) -> BoardCoord? {
        let opponent = stone.opponent
        // 1. 自己一步成五
        for cell in candidates {
            if isWinningMove(cell, for: stone, on: board) { return cell }
        }
        // 2. 堵对手一步成五
        for cell in candidates {
            if isWinningMove(cell, for: opponent, on: board) { return cell }
        }
        // 3. 有 30% 概率选个还不错的点，否则随机
        if Int.random(in: 0..<10) < 3 {
            return bestScoredMove(for: stone, on: board, candidates: candidates, noise: 800)
        }
        return candidates.randomElement()
    }

    private static func isWinningMove(_ cell: BoardCoord, for stone: Stone, on board: Board) -> Bool {
        var test = board
        // 直接检测：临时落子后看是否连五（绕过回合校验）
        test.placeForced(row: cell.row, col: cell.col, stone: stone)
        return test.winningLine(fromRow: cell.row, col: cell.col, stone: stone) != nil
    }

    // MARK: - 中等

    /// 攻防评分：己方进攻分 + 对手防守分（略偏向防守）+ 中心权重
    private static func bestScoredMove(
        for stone: Stone, on board: Board,
        candidates: [BoardCoord], noise: Int = 0
    ) -> BoardCoord? {
        let opponent = stone.opponent
        var best: BoardCoord?
        var bestScore = Int.min
        for cell in candidates {
            let attack = pointScore(cell, for: stone, on: board)
            let defense = pointScore(cell, for: opponent, on: board)
            let center = centerBonus(cell)
            let jitter = noise > 0 ? Int.random(in: 0...noise) : 0
            let score = attack + defense * 9 / 10 + center + jitter
            if score > bestScore {
                bestScore = score
                best = cell
            }
        }
        return best
    }

    // MARK: - 困难

    /// 中等评分 + 一层对手反击预判（选自己最优后，扣掉对手最强回应）
    private static func hardMove(for stone: Stone, on board: Board, candidates: [BoardCoord]) -> BoardCoord? {
        let opponent = stone.opponent
        // 一步必胜或必堵，直接返回
        for cell in candidates where isWinningMove(cell, for: stone, on: board) { return cell }
        for cell in candidates where isWinningMove(cell, for: opponent, on: board) { return cell }

        // 收窄到评分较高的前 12 个候选点，控制耗时
        let ranked = candidates.map { cell -> (BoardCoord, Int) in
            let s = pointScore(cell, for: stone, on: board)
                + pointScore(cell, for: opponent, on: board) * 9 / 10
                + centerBonus(cell)
            return (cell, s)
        }.sorted { $0.1 > $1.1 }
        let top = Array(ranked.prefix(12)).map { $0.0 }

        var best: BoardCoord?
        var bestScore = Int.min
        for cell in top {
            var after = board
            after.placeForced(row: cell.row, col: cell.col, stone: stone)
            let myAttack = pointScore(cell, for: stone, on: board)
            // 对手的最强反击
            let oppCandidates = candidateCells(on: after)
            var oppBest = 0
            for oc in oppCandidates {
                let s = pointScore(oc, for: opponent, on: after)
                if s > oppBest { oppBest = s }
            }
            // 自己落子后的多威胁加分（双三/双四）
            let threat = threatsBonus(cell, for: stone, on: board)
            let score = myAttack + threat - oppBest * 8 / 10 + centerBonus(cell)
            if score > bestScore {
                bestScore = score
                best = cell
            }
        }
        return best ?? top.first
    }

    /// 落子后形成的「活/冲」威胁线数量，双威胁给额外加分
    private static func threatsBonus(_ cell: BoardCoord, for stone: Stone, on board: Board) -> Int {
        var strongLines = 0
        for (dr, dc) in [(0, 1), (1, 0), (1, 1), (1, -1)] {
            let (count, openEnds) = lineCount(fromRow: cell.row, col: cell.col, dr: dr, dc: dc, stone: stone, on: board)
            if count >= 4 && openEnds >= 1 { strongLines += 1 }   // 冲四/活四
            else if count == 3 && openEnds == 2 { strongLines += 1 } // 活三
        }
        return strongLines >= 2 ? 6000 : 0
    }

    // MARK: - 大师（两层 negamax + alpha-beta）

    private static func masterMove(for stone: Stone, on board: Board, candidates: [BoardCoord]) -> BoardCoord? {
        searchMove(for: stone, on: board, candidates: candidates, depth: 2, topK: 8)
    }

    // MARK: - 无敌（三层 negamax + alpha-beta，可识别多步连杀）

    private static func grandmasterMove(for stone: Stone, on board: Board, candidates: [BoardCoord]) -> BoardCoord? {
        searchMove(for: stone, on: board, candidates: candidates, depth: 3, topK: 8)
    }

    /// 带 alpha-beta 剪枝的极小极大搜索；返回从 me 视角的分数
    private static func searchMove(
        for stone: Stone, on board: Board,
        candidates: [BoardCoord], depth: Int, topK: Int
    ) -> BoardCoord? {
        let opponent = stone.opponent
        // 一步必胜 / 必堵，直接返回
        for cell in candidates where isWinningMove(cell, for: stone, on: board) { return cell }
        for cell in candidates where isWinningMove(cell, for: opponent, on: board) { return cell }

        let ranked = rankedCandidates(candidates, for: stone, on: board).prefix(topK).map { $0.0 }
        var best: BoardCoord?
        var bestScore = Int.min
        for cell in ranked {
            var after = board
            after.placeForced(row: cell.row, col: cell.col, stone: stone)
            let score = negamax(after, for: opponent, depth: depth - 1,
                                alpha: Int.min / 4, beta: Int.max / 4, topK: topK)
                + threatsBonus(cell, for: stone, on: board)
            if score > bestScore {
                bestScore = score
                best = cell
            }
        }
        return best ?? ranked.first
    }

    private static func negamax(
        _ board: Board, for me: Stone, depth: Int,
        alpha: Int, beta: Int, topK: Int
    ) -> Int {
        let opponent = me.opponent
        let cands = candidateCells(on: board)
        if cands.isEmpty { return 0 }
        // 轮到 me，一步成五则越早越优
        for cell in cands where isWinningMove(cell, for: me, on: board) {
            return 1_000_000 + depth
        }
        if depth <= 0 {
            return staticEval(board, for: me)
        }
        let ranked = rankedCandidates(cands, for: me, on: board).prefix(topK).map { $0.0 }
        var best = Int.min / 4
        var a = alpha
        for cell in ranked {
            var after = board
            after.placeForced(row: cell.row, col: cell.col, stone: me)
            let score = -negamax(after, for: opponent, depth: depth - 1,
                                 alpha: -beta, beta: -a, topK: topK)
            if score > best { best = score }
            if best > a { a = best }
            if a >= beta { break }
        }
        return best
    }

    /// 静态评估：己方最强进攻点 − 对手最强进攻点（略偏防守）
    private static func staticEval(_ board: Board, for me: Stone) -> Int {
        let opponent = me.opponent
        let cands = candidateCells(on: board)
        var myBest = 0
        var oppBest = 0
        for cell in cands {
            let m = pointScore(cell, for: me, on: board)
            let o = pointScore(cell, for: opponent, on: board)
            if m > myBest { myBest = m }
            if o > oppBest { oppBest = o }
        }
        return myBest - oppBest * 9 / 10
    }

    private static func rankedCandidates(
        _ candidates: [BoardCoord], for stone: Stone, on board: Board
    ) -> [(BoardCoord, Int)] {
        let opponent = stone.opponent
        return candidates.map { cell in
            let s = pointScore(cell, for: stone, on: board)
                + pointScore(cell, for: opponent, on: board) * 9 / 10
                + centerBonus(cell)
            return (cell, s)
        }.sorted { $0.1 > $1.1 }
    }

    // MARK: - 评分核心

    /// 评估在 cell 落 stone 的棋型价值（含连五、活四、冲四、活三、眠三、活二等）
    private static func pointScore(_ cell: BoardCoord, for stone: Stone, on board: Board) -> Int {
        let dirs = [(0, 1), (1, 0), (1, 1), (1, -1)]
        var total = 0
        for (dr, dc) in dirs {
            let (count, openEnds) = lineCount(
                fromRow: cell.row, col: cell.col, dr: dr, dc: dc, stone: stone, on: board
            )
            total += patternScore(count: count, openEnds: openEnds)
        }
        return total
    }

    /// 统计从 cell 沿 (dr,dc) 及反方向的连续同色子数与两端开放数
    private static func lineCount(
        fromRow row: Int, col: Int, dr: Int, dc: Int,
        stone: Stone, on board: Board
    ) -> (count: Int, openEnds: Int) {
        var count = 1
        // 正方向
        var r = row + dr, c = col + dc
        while r >= 0, r < Board.size, c >= 0, c < Board.size, board.stone(at: r, col: c) == stone {
            count += 1; r += dr; c += dc
        }
        let openPositive = r >= 0 && r < Board.size && c >= 0 && c < Board.size && board.isEmpty(r, c)
        // 反方向
        r = row - dr; c = col - dc
        while r >= 0, r < Board.size, c >= 0, c < Board.size, board.stone(at: r, col: c) == stone {
            count += 1; r -= dr; c -= dc
        }
        let openNegative = r >= 0 && r < Board.size && c >= 0 && c < Board.size && board.isEmpty(r, c)
        return (count, (openPositive ? 1 : 0) + (openNegative ? 1 : 0))
    }

    /// 连子数与开放端 → 分值
    private static func patternScore(count: Int, openEnds: Int) -> Int {
        switch count {
        case 5...: return 1_000_000
        case 4:
            if openEnds == 2 { return 100_000 }   // 活四
            if openEnds == 1 { return 10_000 }    // 冲四
            return 0
        case 3:
            if openEnds == 2 { return 10_000 }    // 活三
            if openEnds == 1 { return 1_000 }     // 眠三
            return 0
        case 2:
            if openEnds == 2 { return 1_000 }     // 活二
            if openEnds == 1 { return 100 }
            return 0
        case 1:
            if openEnds == 2 { return 50 }
            return 10
        default:
            return 0
        }
    }

    private static func centerBonus(_ cell: BoardCoord) -> Int {
        let c = Board.size / 2
        let dist = abs(cell.row - c) + abs(cell.col - c)
        return max(0, 14 - dist)
    }
}

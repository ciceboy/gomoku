import Foundation

/// 五子棋 AI（简单 / 中等 / 困难 / 大师 / 无敌 五档）
/// 统一威胁分级：一步成五 > 堵对手一步成五 > 自己活四 > 堵对手活四（含活三两端）> 造势/深搜
enum GomokuAI {

    private static let dirs = [(0, 1), (1, 0), (1, 1), (1, -1)]
    private static let inf = Int.max / 4

    // MARK: - 对外入口

    /// 为指定棋子计算最佳落点
    static func bestMove(for stone: Stone, on board: Board, difficulty: AIDifficulty) -> BoardCoord? {
        let candidates = candidateCells(on: board)
        guard !candidates.isEmpty else { return nil }
        let opponent = stone.opponent

        // 1. 自己一步成五（必胜）
        for cell in candidates where isWinningMove(cell, for: stone, on: board) { return cell }
        // 2. 堵对手一步成五（必堵）
        for cell in candidates where isWinningMove(cell, for: opponent, on: board) { return cell }
        // 3~4. 自己活四（必胜威胁）/ 堵对手活四（即活三两端，必须提前封）
        if difficulty != .easy {
            for cell in candidates where isLiveFourMove(cell, for: stone, on: board) { return cell }
            for cell in candidates where isLiveFourMove(cell, for: opponent, on: board) { return cell }
        }

        switch difficulty {
        case .easy:
            // 休闲手感：30% 概率选个还不错的点，其余随机
            if Int.random(in: 0..<10) < 3 {
                return bestScoredMove(for: stone, on: board, candidates: candidates, defWeight: 1.0, noise: 800)
            }
            return candidates.randomElement()

        case .medium:
            return bestScoredMove(for: stone, on: board, candidates: candidates, defWeight: 1.0)

        case .hard:
            return hardMove(for: stone, on: board, candidates: candidates, defWeight: 1.0)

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

    // MARK: - 威胁识别

    /// 落子后是否一步成五
    private static func isWinningMove(_ cell: BoardCoord, for stone: Stone, on board: Board) -> Bool {
        var test = board
        test.placeForced(row: cell.row, col: cell.col, stone: stone)
        return test.winningLine(fromRow: cell.row, col: cell.col, stone: stone) != nil
    }

    /// 落子后是否形成活四（四连且两端空，对手无法双防，等价于必胜威胁）
    private static func isLiveFourMove(_ cell: BoardCoord, for stone: Stone, on board: Board) -> Bool {
        for (dr, dc) in dirs {
            let (count, openEnds) = lineCount(fromRow: cell.row, col: cell.col, dr: dr, dc: dc, stone: stone, on: board)
            if count == 4 && openEnds == 2 { return true }
        }
        return false
    }

    // MARK: - 中等（攻防对称评分）

    /// 己方进攻分 + 对手防守分 × 防守权重 + 中心权重
    private static func bestScoredMove(
        for stone: Stone, on board: Board,
        candidates: [BoardCoord], defWeight: Double, noise: Int = 0
    ) -> BoardCoord? {
        let opponent = stone.opponent
        var best: BoardCoord?
        var bestScore = Int.min
        for cell in candidates {
            let attack = pointScore(cell, for: stone, on: board)
            let defense = pointScore(cell, for: opponent, on: board)
            let center = centerBonus(cell)
            let jitter = noise > 0 ? Int.random(in: 0...noise) : 0
            let score = attack + Int(Double(defense) * defWeight) + center + jitter
            if score > bestScore {
                bestScore = score
                best = cell
            }
        }
        return best
    }

    // MARK: - 困难（一层反击预判 + 紧迫威胁扣分）

    private static func hardMove(for stone: Stone, on board: Board, candidates: [BoardCoord], defWeight: Double) -> BoardCoord? {
        let opponent = stone.opponent
        let ranked = rankedCandidates(candidates, for: stone, on: board, defWeight: defWeight).prefix(12).map { $0.0 }
        var best: BoardCoord?
        var bestScore = Int.min
        for cell in ranked {
            var after = board
            after.placeForced(row: cell.row, col: cell.col, stone: stone)
            let oppCandidates = candidateCells(on: after)
            // 对手的最强反击（落子后的真实局面）
            var oppBest = 0
            for oc in oppCandidates {
                let s = pointScore(oc, for: opponent, on: after)
                if s > oppBest { oppBest = s }
            }
            // 对手活四/冲四才算紧迫威胁（活三已由分级处理，先手扩张活三更有利）
            var oppUrgent = 0
            for oc in oppCandidates {
                for (dr, dc) in dirs {
                    let (n, oe) = lineCount(fromRow: oc.row, col: oc.col, dr: dr, dc: dc, stone: opponent, on: after)
                    if n == 4 && oe >= 1 { oppUrgent += 1 }
                }
            }
            let score = pointScore(cell, for: stone, on: after)
                + threatsBonus(cell, for: stone, on: board) * 2
                - Int(Double(oppBest) * 0.6)
                - 3000 * oppUrgent
                + centerBonus(cell)
            if score > bestScore {
                bestScore = score
                best = cell
            }
        }
        return best ?? ranked.first
    }

    /// 落子后形成的「活/冲」威胁线数量，双威胁给额外加分
    private static func threatsBonus(_ cell: BoardCoord, for stone: Stone, on board: Board) -> Int {
        var strongLines = 0
        for (dr, dc) in dirs {
            let (count, openEnds) = lineCount(fromRow: cell.row, col: cell.col, dr: dr, dc: dc, stone: stone, on: board)
            if count >= 4 && openEnds >= 1 { strongLines += 1 }   // 冲四/活四
            else if count == 3 && openEnds == 2 { strongLines += 1 } // 活三
        }
        return strongLines >= 2 ? 6000 : 0
    }

    // MARK: - 大师（2 层 negamax + alpha-beta）

    private static func masterMove(for stone: Stone, on board: Board, candidates: [BoardCoord]) -> BoardCoord? {
        searchMove(for: stone, on: board, candidates: candidates, depth: 2, topK: 12, defWeight: 1.0)
    }

    // MARK: - 无敌（3 层 negamax + alpha-beta）

    private static func grandmasterMove(for stone: Stone, on board: Board, candidates: [BoardCoord]) -> BoardCoord? {
        searchMove(for: stone, on: board, candidates: candidates, depth: 3, topK: 12, defWeight: 1.05)
    }

    /// 带 alpha-beta 剪枝的极小极大搜索；顶层取负号，返回我方视角分数对应的最佳落点
    private static func searchMove(
        for stone: Stone, on board: Board,
        candidates: [BoardCoord], depth: Int, topK: Int, defWeight: Double
    ) -> BoardCoord? {
        let opponent = stone.opponent
        let ranked = rankedCandidates(candidates, for: stone, on: board, defWeight: defWeight).prefix(topK).map { $0.0 }
        var best: BoardCoord?
        var bestScore = Int.min
        for cell in ranked {
            var after = board
            after.placeForced(row: cell.row, col: cell.col, stone: stone)
            // negamax 返回的是对手视角分数，取负号转为我方视角（修复原顶层符号错误）
            let score = -negamax(after, for: opponent, depth: depth - 1,
                                 alpha: -inf, beta: inf, topK: topK, defWeight: defWeight)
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
        alpha: Int, beta: Int, topK: Int, defWeight: Double
    ) -> Int {
        let opponent = me.opponent
        let cands = candidateCells(on: board)
        if cands.isEmpty { return 0 }
        // 轮到 me，一步成五则越早越优
        for cell in cands where isWinningMove(cell, for: me, on: board) {
            return 1_000_000 + depth
        }
        if depth <= 0 {
            return staticEval(board, for: me, defWeight: defWeight)
        }
        let ranked = rankedCandidates(cands, for: me, on: board, defWeight: defWeight).prefix(topK).map { $0.0 }
        var best = -inf
        var a = alpha
        for cell in ranked {
            var after = board
            after.placeForced(row: cell.row, col: cell.col, stone: me)
            let score = -negamax(after, for: opponent, depth: depth - 1,
                                 alpha: -beta, beta: -a, topK: topK, defWeight: defWeight)
            if score > best { best = score }
            if best > a { a = best }
            if a >= beta { break }
        }
        return best
    }

    /// 静态评估：己方最强进攻点 − 对手最强进攻点 × 防守权重 − 对手活三/冲四组合威胁
    private static func staticEval(_ board: Board, for me: Stone, defWeight: Double) -> Int {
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
        let oppThreat = strongThreatCount(cands, for: opponent, on: board)
        let myThreat = strongThreatCount(cands, for: me, on: board)
        return myBest - Int(Double(oppBest) * defWeight) - 3000 * (oppThreat - myThreat)
    }

    /// 统计某方活三/冲四的威胁点数量
    private static func strongThreatCount(_ candidates: [BoardCoord], for stone: Stone, on board: Board) -> Int {
        var count = 0
        for cell in candidates {
            for (dr, dc) in dirs {
                let (n, oe) = lineCount(fromRow: cell.row, col: cell.col, dr: dr, dc: dc, stone: stone, on: board)
                if (n == 4 && oe >= 1) || (n == 3 && oe == 2) { count += 1; break }
            }
        }
        return count
    }

    private static func rankedCandidates(
        _ candidates: [BoardCoord], for stone: Stone, on board: Board, defWeight: Double
    ) -> [(BoardCoord, Int)] {
        let opponent = stone.opponent
        return candidates.map { cell in
            let s = pointScore(cell, for: stone, on: board)
                + Int(Double(pointScore(cell, for: opponent, on: board)) * defWeight)
                + centerBonus(cell)
            return (cell, s)
        }.sorted { $0.1 > $1.1 }
    }

    // MARK: - 评分核心

    /// 评估在 cell 落 stone 的棋型价值（含连五、活四、冲四、活三、眠三、活二等）
    private static func pointScore(_ cell: BoardCoord, for stone: Stone, on board: Board) -> Int {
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
        var r = row + dr, c = col + dc
        while r >= 0, r < Board.size, c >= 0, c < Board.size, board.stone(at: r, col: c) == stone {
            count += 1; r += dr; c += dc
        }
        let openPositive = r >= 0 && r < Board.size && c >= 0 && c < Board.size && board.isEmpty(r, c)
        r = row - dr; c = col - dc
        while r >= 0, r < Board.size, c >= 0, c < Board.size, board.stone(at: r, col: c) == stone {
            count += 1; r -= dr; c -= dc
        }
        let openNegative = r >= 0 && r < Board.size && c >= 0 && c < Board.size && board.isEmpty(r, c)
        return (count, (openPositive ? 1 : 0) + (openNegative ? 1 : 0))
    }

    /// 连子数与开放端 → 分值（活四 > 冲四 > 活三）
    private static func patternScore(count: Int, openEnds: Int) -> Int {
        switch count {
        case 5...: return 1_000_000
        case 4:
            if openEnds == 2 { return 100_000 }   // 活四
            if openEnds == 1 { return 15_000 }    // 冲四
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

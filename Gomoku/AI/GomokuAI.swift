import Foundation

/// 五子棋 AI（简单 / 中等 / 困难 / 大师 / 无敌 五档）
///
/// 相比早期的「连续子计数 + 单点评分」，本实现有三处实质升级：
/// 1. 完整棋型识别：把落点沿 4 个方向的 9 格窗口编码为 'X'(己方)/'O'(对方或边界)/'.'(空)，
///    预计算全部 3^9 种窗口的精确棋型分（含跳冲四、跳活四、跳活三、跳活二等跳棋型），查表 O(1)。
/// 2. VCF 连续冲四连杀：只枚举强制点（成五/活四/冲四），对手应手唯一，分支极小但威力大。
/// 3. 整盘评估 + 带 α-β 剪枝与时间预算的 negamax：双杀识别、 defender 先手意识，各档按深度与连杀能力真正拉开。
enum GomokuAI {

    private static let dirs = [(0, 1), (1, 0), (1, 1), (1, -1)]
    private static let inf = Int.max / 8

    // 棋型分值（预计算表与评估共用）
    private static let scoreFive = 5_000_000
    private static let scoreOpenFour = 500_000
    private static let scoreFour = 50_000
    private static let scoreOpenThree = 10_000
    private static let scoreSleepThree = 1_500
    private static let scoreOpenTwo = 1_000

    /// 搜索时间/节点预算，防止高档位卡死主线程
    private final class SearchContext {
        let deadline: Date
        var nodes = 0
        var aborted = false
        init(timeLimit: TimeInterval) { deadline = Date().addingTimeInterval(timeLimit) }
        /// 每 128 节点检查一次超时
        @inline(__always) func check() -> Bool {
            nodes += 1
            if nodes & 127 == 0, Date() > deadline { aborted = true }
            return aborted
        }
    }

    // MARK: - 9 格窗口模式表（3^9 = 19683 种，含全部跳棋型）

    /// 用「成五点」递归定义精确计算单个 9 格窗口的棋型分（中心已假设为己方落子）
    private static func evalPattern(_ line: [Character]) -> Int {
        if hasFive(line) { return scoreFive }
        let fp = fivePoints(line)
        if fp.count >= 2 { return scoreOpenFour }   // 活四：两个及以上成五点，对手堵不完
        if fp.count == 1 { return scoreFour }       // 冲四：唯一成五点
        // 活三：存在一个空位，己方填入后成为活四
        var openThree = false
        var sleepThree = false
        for i in 0..<line.count where line[i] == "." {
            var t = line
            t[i] = "X"
            let fp2 = fivePoints(t)
            if fp2.count >= 2 { openThree = true; break }
            if fp2.count == 1 { sleepThree = true }
        }
        if openThree { return scoreOpenThree }
        if sleepThree { return scoreSleepThree }
        let s = String(line)
        if s.contains(".XX.") || s.contains(".X.X.") || s.contains(".X..X.") { return scoreOpenTwo }
        if s.contains("XX") || s.contains("X.X") { return 200 }
        return 0
    }

    private static func hasFive(_ line: [Character]) -> Bool {
        for i in 0...(line.count - 5) {
            if line[i] == "X" && line[i + 1] == "X" && line[i + 2] == "X"
                && line[i + 3] == "X" && line[i + 4] == "X" { return true }
        }
        return false
    }

    /// 窗口内己方再落一子即可连五的空位索引
    private static func fivePoints(_ line: [Character]) -> [Int] {
        var pts: [Int] = []
        for i in 0..<line.count where line[i] == "." {
            var t = line
            t[i] = "X"
            if hasFive(t) { pts.append(i) }
        }
        return pts
    }

    private static let patternTable: [Int] = {
        var table = [Int](repeating: 0, count: 19683)
        for code in 0..<19683 {
            var c = code
            var line = [Character](repeating: "O", count: 9)
            for i in stride(from: 8, through: 0, by: -1) {
                let d = c % 3
                c /= 3
                line[i] = d == 0 ? "X" : (d == 1 ? "." : "O")
            }
            table[code] = evalPattern(line)
        }
        return table
    }()

    private static func patternScore(_ line: [Character]) -> Int {
        var code = 0
        for ch in line {
            code = code * 3 + (ch == "X" ? 0 : (ch == "." ? 1 : 2))
        }
        return patternTable[code]
    }

    /// 以 cell 为中心沿 (dr,dc) 取偏移 -4...+4 的 9 格窗口。
    /// 'X'=己方（含中心假设落子），'.'=空，'O'=对方或边界（对己方而言都是堵）
    private static func lineWindow(
        cell: BoardCoord, dr: Int, dc: Int, stone: Stone, on board: Board
    ) -> [Character] {
        var line: [Character] = []
        line.reserveCapacity(9)
        for k in -4...4 {
            let r = cell.row + dr * k
            let c = cell.col + dc * k
            if k == 0 {
                line.append("X")
            } else if r < 0 || r >= Board.size || c < 0 || c >= Board.size {
                line.append("O")
            } else if let s = board.stone(at: r, col: c) {
                line.append(s == stone ? "X" : "O")
            } else {
                line.append(".")
            }
        }
        return line
    }

    /// 落子强度等级：3=直接连五，2=活四，1=冲四，0=其它
    private static func fourLevel(_ cell: BoardCoord, for stone: Stone, on board: Board) -> Int {
        var best = 0
        for (dr, dc) in dirs {
            let v = patternScore(lineWindow(cell: cell, dr: dr, dc: dc, stone: stone, on: board))
            if v >= scoreFive { return 3 }
            if v == scoreOpenFour { best = max(best, 2) }
            else if v == scoreFour { best = max(best, 1) }
        }
        return best
    }

    // MARK: - 对外入口

    static func bestMove(for stone: Stone, on board: Board, difficulty: AIDifficulty) -> BoardCoord? {
        let candidates = candidateCells(on: board)
        guard !candidates.isEmpty else { return nil }
        let opponent = stone.opponent
        let timeLimit: TimeInterval = difficulty == .grandmaster ? 1.2 : 0.55
        let ctx = SearchContext(timeLimit: timeLimit)

        // 1. 自己一步成五（必胜，全档位）
        for cell in candidates where fourLevel(cell, for: stone, on: board) == 3 { return cell }
        // 2. 堵对手一步成五（必防，全档位）
        for cell in candidates where fourLevel(cell, for: opponent, on: board) == 3 { return cell }

        switch difficulty {
        case .easy:
            // 休闲手感：以评分选点为主，保留少量随机性，不再全盘乱下。
            // 会正常堵冲四、做活二、往中心靠，但不像中等档那样做威胁分级。
            let defWeight = 1.05
            if Int.random(in: 0..<10) < 7 {
                return bestScoredMove(for: stone, on: board, candidates: candidates,
                                      defWeight: defWeight, noise: 600, ctx: ctx)
            }
            let top = rankedCandidates(candidates, for: stone, on: board, defWeight: defWeight)
                .prefix(4).map { $0.0 }
            return top.randomElement() ?? candidates.randomElement()

        case .medium:
            // 一层评分 + 关键威胁分级（活四/冲四必应，活三提前封）
            if let m = priorityMove(stone, opponent, candidates, board) { return m }
            return bestScoredMove(for: stone, on: board, candidates: candidates,
                                  defWeight: 1.0, noise: 0, ctx: ctx)

        case .hard:
            if let m = priorityMove(stone, opponent, candidates, board) { return m }
            if let vcf = findVCF(board, for: stone, depth: 8, ctx: ctx) { return vcf }
            return searchMove(for: stone, on: board, candidates: candidates,
                              depth: 2, topK: 10, ctx: ctx)

        case .master:
            if let m = priorityMove(stone, opponent, candidates, board) { return m }
            if let vcf = findVCF(board, for: stone, depth: 10, ctx: ctx) { return vcf }
            // 对手若先手能连冲四杀，先拆掉其首手
            if let oppVcf = findVCF(board, for: opponent, depth: 6, ctx: ctx) { return oppVcf }
            return searchMove(for: stone, on: board, candidates: candidates,
                              depth: 3, topK: 10, ctx: ctx)

        case .grandmaster:
            if let m = priorityMove(stone, opponent, candidates, board) { return m }
            if let vcf = findVCF(board, for: stone, depth: 12, ctx: ctx) { return vcf }
            if let oppVcf = findVCF(board, for: opponent, depth: 8, ctx: ctx) { return oppVcf }
            return searchMove(for: stone, on: board, candidates: candidates,
                              depth: 4, topK: 10, ctx: ctx)
        }
    }

    // MARK: - 候选点（稳定排序）

    /// 只考虑已有棋子周围 2 格内的空点；空盘时取中心。排序确定，避免同分时落点飘忽。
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
        return set.sorted { a, b in
            if a.row != b.row { return a.row < b.row }
            return a.col < b.col
        }
    }

    // MARK: - 威胁分级

    /// 顺序：自己活四(必胜) > 对手活四(必堵) > 对手冲四(必堵) > 自己冲四(主动)
    /// 对手活三两端填入即成活四，会被「对手活四」提前封住，因此中高档不会漏防活三。
    private static func priorityMove(
        _ me: Stone, _ opp: Stone, _ candidates: [BoardCoord], _ board: Board
    ) -> BoardCoord? {
        for c in candidates where fourLevel(c, for: me, on: board) == 2 { return c }
        for c in candidates where fourLevel(c, for: opp, on: board) == 2 { return c }
        for c in candidates where fourLevel(c, for: opp, on: board) == 1 { return c }
        for c in candidates where fourLevel(c, for: me, on: board) == 1 { return c }
        return nil
    }

    /// 对手一步成五的所有堵点
    private static func winningBlockPoints(_ board: Board, for stone: Stone) -> [BoardCoord] {
        candidateCells(on: board).filter { fourLevel($0, for: stone, on: board) == 3 }
    }

    // MARK: - VCF（连续冲四胜）

    /// 找一条「连续冲四（或活四）逼胜」序列，返回首手；找不到返回 nil。
    /// 只枚举强制点，对手应手基本唯一，分支极小但能发现多步连杀。
    private static func findVCF(
        _ board: Board, for me: Stone, depth: Int, ctx: SearchContext
    ) -> BoardCoord? {
        if depth <= 0 || ctx.check() { return nil }
        let opp = me.opponent
        var forcing: [(BoardCoord, Int)] = []
        for cell in candidateCells(on: board) {
            let lvl = fourLevel(cell, for: me, on: board)
            if lvl >= 1 { forcing.append((cell, lvl)) }
        }
        // 活四必胜，直接返回
        for (cell, lvl) in forcing where lvl >= 2 { return cell }
        // 逐一尝试冲四，看对手唯一应手后能否继续 VCF
        for (cell, _) in forcing {
            if ctx.check() { break }
            var after = board
            after.placeForced(row: cell.row, col: cell.col, stone: me)
            let blocks = winningBlockPoints(after, for: opp)
            // 0 个成五点说明不是有效冲四；>=2 个说明其实是活四，上面已处理
            if blocks.count != 1 { continue }
            var replied = after
            replied.placeForced(row: blocks[0].row, col: blocks[0].col, stone: opp)
            if findVCF(replied, for: me, depth: depth - 1, ctx: ctx) != nil { return cell }
        }
        return nil
    }

    // MARK: - 一层评分

    private static func bestScoredMove(
        for stone: Stone, on board: Board,
        candidates: [BoardCoord], defWeight: Double, noise: Int, ctx: SearchContext
    ) -> BoardCoord? {
        let opponent = stone.opponent
        var best: BoardCoord?
        var bestScore = Int.min
        for cell in candidates {
            if ctx.aborted { break }
            let attack = pointScore(cell, for: stone, on: board)
            let defense = pointScore(cell, for: opponent, on: board)
            let jitter = noise > 0 ? Int.random(in: 0...noise) : 0
            let score = attack + Int(Double(defense) * defWeight) + centerBonus(cell) + jitter
            if score > bestScore {
                bestScore = score
                best = cell
            }
        }
        return best ?? candidates.first
    }

    private static func pointScore(_ cell: BoardCoord, for stone: Stone, on board: Board) -> Int {
        var total = 0
        var strongLines = 0
        for (dr, dc) in dirs {
            let v = patternScore(lineWindow(cell: cell, dr: dr, dc: dc, stone: stone, on: board))
            total += v
            if v >= scoreOpenThree { strongLines += 1 }
        }
        // 一子双杀（双活三 / 冲四活三 / 双冲四）额外加分
        if strongLines >= 2 { total += 30_000 }
        return total
    }

    // MARK: - negamax + α-β

    private static func searchMove(
        for stone: Stone, on board: Board, candidates: [BoardCoord],
        depth: Int, topK: Int, ctx: SearchContext
    ) -> BoardCoord? {
        let ranked = rankedCandidates(candidates, for: stone, on: board, defWeight: 1.0)
            .prefix(topK).map { $0.0 }
        var best: BoardCoord?
        var bestScore = Int.min
        var alpha = -inf
        for cell in ranked {
            if ctx.check() { break }
            var after = board
            after.placeForced(row: cell.row, col: cell.col, stone: stone)
            let score = -negamax(after, for: stone.opponent, depth: depth - 1,
                                 alpha: -inf, beta: -alpha, topK: topK, ctx: ctx)
            if score > bestScore { bestScore = score; best = cell }
            if bestScore > alpha { alpha = bestScore }
        }
        return best ?? ranked.first
    }

    private static func negamax(
        _ board: Board, for me: Stone, depth: Int,
        alpha: Int, beta: Int, topK: Int, ctx: SearchContext
    ) -> Int {
        if ctx.check() { return 0 }
        let cands = candidateCells(on: board)
        if cands.isEmpty { return 0 }
        // 轮到 me，一步成五则越早越优
        for cell in cands where fourLevel(cell, for: me, on: board) == 3 {
            return 1_000_000 + depth * 100
        }
        if depth <= 0 { return staticEval(board, for: me) }
        let ranked = rankedCandidates(cands, for: me, on: board, defWeight: 1.0)
            .prefix(topK).map { $0.0 }
        var best = -inf
        var a = alpha
        for cell in ranked {
            var after = board
            after.placeForced(row: cell.row, col: cell.col, stone: me)
            let score = -negamax(after, for: me.opponent, depth: depth - 1,
                                 alpha: -beta, beta: -a, topK: topK, ctx: ctx)
            if score > best { best = score }
            if best > a { a = best }
            if a >= beta { break }
        }
        return best
    }

    /// 整盘静态评估：双方最强落点分 + 强威胁点数量差（冲四/活四/活三）
    private static func staticEval(_ board: Board, for me: Stone) -> Int {
        let opponent = me.opponent
        let cands = candidateCells(on: board)
        var myBest = 0, oppBest = 0
        var myThreat = 0, oppThreat = 0
        for cell in cands {
            let m = pointScore(cell, for: me, on: board)
            let o = pointScore(cell, for: opponent, on: board)
            if m > myBest { myBest = m }
            if o > oppBest { oppBest = o }
            if isStrongThreat(cell, for: me, on: board) { myThreat += 1 }
            if isStrongThreat(cell, for: opponent, on: board) { oppThreat += 1 }
        }
        return myBest - oppBest + 2_000 * (myThreat - oppThreat)
    }

    private static func isStrongThreat(_ cell: BoardCoord, for stone: Stone, on board: Board) -> Bool {
        for (dr, dc) in dirs {
            if patternScore(lineWindow(cell: cell, dr: dr, dc: dc, stone: stone, on: board))
                >= scoreOpenThree { return true }
        }
        return false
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
        }.sorted { a, b in
            if a.1 != b.1 { return a.1 > b.1 }
            if a.0.row != b.0.row { return a.0.row < b.0.row }
            return a.0.col < b.0.col
        }
    }

    private static func centerBonus(_ cell: BoardCoord) -> Int {
        let c = Board.size / 2
        let dist = abs(cell.row - c) + abs(cell.col - c)
        return max(0, 14 - dist)
    }
}

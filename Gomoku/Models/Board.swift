import Foundation

/// 标准 15×15 五子棋棋盘（休闲规则：无禁手，横竖斜任意方向连成 5 子即胜）
struct Board: Equatable {
    static let size = 15
    static let winLength = 5

    /// grid[row][col]，nil 表示空位
    private(set) var grid: [[Stone?]]
    /// 落子历史，用于悔棋
    private(set) var moves: [Move]
    /// 当前该谁落子
    private(set) var currentTurn: Stone
    /// 胜负结果
    private(set) var result: GameResult

    init() {
        grid = Array(repeating: Array(repeating: nil, count: Board.size), count: Board.size)
        moves = []
        currentTurn = .black
        result = .ongoing
    }

    /// 从落子历史重建棋盘（用于同步与悔棋）
    init(moves: [Move]) {
        self.init()
        for move in moves {
            _ = place(row: move.row, col: move.col, stone: move.stone)
        }
    }

    func stone(at row: Int, col: Int) -> Stone? {
        guard row >= 0, row < Board.size, col >= 0, col < Board.size else { return nil }
        return grid[row][col]
    }

    func isEmpty(_ row: Int, _ col: Int) -> Bool {
        stone(at: row, col: col) == nil
    }

    var isFull: Bool { moves.count == Board.size * Board.size }

    /// 在空位落子。成功返回 true 并更新胜负/回合；非法返回 false
    @discardableResult
    mutating func place(row: Int, col: Int, stone: Stone) -> Bool {
        guard case .ongoing = result,
              row >= 0, row < Board.size, col >= 0, col < Board.size,
              grid[row][col] == nil,
              stone == currentTurn else { return false }
        grid[row][col] = stone
        moves.append(Move(row: row, col: col, stone: stone))
        if let line = winningLine(fromRow: row, col: col, stone: stone) {
            result = .win(stone, line: line)
        } else if isFull {
            result = .draw
        } else {
            currentTurn = stone.opponent
        }
        return true
    }

    /// 悔棋：回退一步（若对局已结束也会解除结果）
    @discardableResult
    mutating func undo() -> Bool {
        guard let last = moves.popLast() else { return false }
        grid[last.row][last.col] = nil
        currentTurn = last.stone
        result = .ongoing
        return true
    }

    /// 悔棋 n 步
    @discardableResult
    mutating func undo(steps: Int) -> Bool {
        guard steps > 0 else { return false }
        var ok = false
        for _ in 0..<steps { ok = undo() || ok }
        return ok
    }

    /// 认输
    mutating func resign(by stone: Stone) {
        guard case .ongoing = result else { return }
        result = .win(stone.opponent, line: [])
    }

    /// 仅供同步使用：强制设置当前回合
    mutating func forceTurn(_ stone: Stone) {
        guard case .ongoing = result else { return }
        currentTurn = stone
    }

    /// 仅供 AI 模拟：绕过回合限制直接落子
    mutating func placeForced(row: Int, col: Int, stone: Stone) {
        guard row >= 0, row < Board.size, col >= 0, col < Board.size, grid[row][col] == nil else { return }
        grid[row][col] = stone
        moves.append(Move(row: row, col: col, stone: stone))
    }

    /// 从最后落子点出发，检查四个方向是否连成 5 子，返回连线坐标
    func winningLine(fromRow row: Int, col: Int, stone: Stone) -> [BoardCoord]? {
        let directions = [(0, 1), (1, 0), (1, 1), (1, -1)]
        for (dr, dc) in directions {
            var line: [BoardCoord] = [BoardCoord(row: row, col: col)]
            // 正方向
            var r = row + dr, c = col + dc
            while r >= 0, r < Board.size, c >= 0, c < Board.size, grid[r][c] == stone {
                line.append(BoardCoord(row: r, col: c))
                r += dr; c += dc
            }
            // 反方向
            r = row - dr; c = col - dc
            while r >= 0, r < Board.size, c >= 0, c < Board.size, grid[r][c] == stone {
                line.insert(BoardCoord(row: r, col: c), at: 0)
                r -= dr; c -= dc
            }
            if line.count >= Board.winLength {
                return line
            }
        }
        return nil
    }

    /// 所有空位
    var emptyCells: [BoardCoord] {
        var cells: [BoardCoord] = []
        for r in 0..<Board.size {
            for c in 0..<Board.size where grid[r][c] == nil {
                cells.append(BoardCoord(row: r, col: c))
            }
        }
        return cells
    }
}

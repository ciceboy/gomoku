import Foundation

/// 中国象棋棋盘：9 列 × 10 行，红方在下（row 5...9）先手，黑方在上（row 0...4）
struct XiangqiBoard: Equatable {
    static let rows = 10
    static let cols = 9

    private(set) var grid: [[XiangqiPiece?]]
    private(set) var moves: [XiangqiMove]
    private(set) var currentTurn: XiangqiSide
    private(set) var result: XiangqiResult
    /// 连续无吃子半回合数（用于和棋判定）
    private(set) var quietHalfMoves = 0

    init() {
        grid = Array(repeating: Array(repeating: nil, count: Self.cols), count: Self.rows)
        moves = []
        currentTurn = .red
        result = .ongoing
        setupInitial()
    }

    /// 从走法序列重建（蓝牙同步 / 悔棋）
    init(moves: [XiangqiMove]) {
        self.init()
        for m in moves { _ = applyForced(m) }
        updateResult()
    }

    /// 从指定棋子布局构造局面（单元测试 / 残局推演用）
    init(pieces: [(Int, Int, XiangqiPiece)], turn: XiangqiSide = .red) {
        grid = Array(repeating: Array(repeating: nil, count: Self.cols), count: Self.rows)
        moves = []
        currentTurn = turn
        result = .ongoing
        quietHalfMoves = 0
        for (r, c, p) in pieces where r >= 0 && r < Self.rows && c >= 0 && c < Self.cols {
            grid[r][c] = p
        }
    }

    private mutating func setupInitial() {
        let back: [XiangqiPieceType] = [.chariot, .horse, .elephant, .advisor,
                                        .general, .advisor, .elephant, .horse, .chariot]
        for (c, t) in back.enumerated() {
            grid[0][c] = XiangqiPiece(type: t, side: .black)
            grid[9][c] = XiangqiPiece(type: t, side: .red)
        }
        grid[2][1] = XiangqiPiece(type: .cannon, side: .black)
        grid[2][7] = XiangqiPiece(type: .cannon, side: .black)
        grid[7][1] = XiangqiPiece(type: .cannon, side: .red)
        grid[7][7] = XiangqiPiece(type: .cannon, side: .red)
        for c in stride(from: 0, to: 9, by: 2) {
            grid[3][c] = XiangqiPiece(type: .soldier, side: .black)
            grid[6][c] = XiangqiPiece(type: .soldier, side: .red)
        }
    }

    func piece(at row: Int, col: Int) -> XiangqiPiece? {
        guard row >= 0, row < Self.rows, col >= 0, col < Self.cols else { return nil }
        return grid[row][col]
    }

    func isEmpty(_ row: Int, _ col: Int) -> Bool { piece(at: row, col: col) == nil }

    func generalPosition(for side: XiangqiSide) -> XiangqiCoord? {
        for r in 0..<Self.rows {
            for c in 0..<Self.cols {
                if let p = grid[r][c], p.side == side, p.type == .general {
                    return XiangqiCoord(row: r, col: c)
                }
            }
        }
        return nil
    }

    /// 执行一步合法走法并刷新胜负结果，返回是否成功
    @discardableResult
    mutating func apply(_ move: XiangqiMove) -> Bool {
        guard case .ongoing = result,
              move.piece.side == currentTurn,
              piece(at: move.fromRow, col: move.fromCol) == move.piece,
              isPseudoLegal(move),
              isLegal(move) else { return false }
        applyForced(move)
        updateResult()
        return true
    }

    /// 是否为伪合法走法：符合该棋子的走法规则，且不能吃己方棋子
    func isPseudoLegal(_ move: XiangqiMove) -> Bool {
        guard let p = piece(at: move.fromRow, col: move.fromCol), p == move.piece else { return false }
        if let target = piece(at: move.toRow, col: move.toCol), target.side == p.side { return false }
        let targets = pseudoLegalTargets(for: p, at: XiangqiCoord(row: move.fromRow, col: move.fromCol))
        return targets.contains(XiangqiCoord(row: move.toRow, col: move.toCol))
    }

    /// 从坐标落子（自动构造 XiangqiMove），供 UI 调用
    @discardableResult
    mutating func move(fromRow: Int, fromCol: Int, toRow: Int, toCol: Int) -> Bool {
        guard let p = piece(at: fromRow, col: fromCol), p.side == currentTurn else { return false }
        let m = XiangqiMove(fromRow: fromRow, fromCol: fromCol, toRow: toRow, toCol: toCol,
                            piece: p, captured: piece(at: toRow, col: toCol))
        return apply(m)
    }

    /// 仅供 AI 模拟 / 同步：绕过合法性直接落子
    @discardableResult
    mutating func applyForced(_ move: XiangqiMove) -> Bool {
        grid[move.fromRow][move.fromCol] = nil
        grid[move.toRow][move.toCol] = move.piece
        moves.append(move)
        quietHalfMoves = move.captured == nil ? quietHalfMoves + 1 : 0
        currentTurn = move.piece.side.opponent
        return true
    }

    /// 悔棋一步
    @discardableResult
    mutating func undo() -> Bool {
        guard let last = moves.popLast() else { return false }
        grid[last.fromRow][last.fromCol] = last.piece
        grid[last.toRow][last.toCol] = last.captured
        currentTurn = last.piece.side
        result = .ongoing
        quietHalfMoves = 0
        return true
    }

    mutating func undo(steps: Int) -> Bool {
        guard steps > 0 else { return false }
        var ok = false
        for _ in 0..<steps { ok = undo() || ok }
        return ok
    }

    mutating func resign(by side: XiangqiSide) {
        guard case .ongoing = result else { return }
        result = .win(side.opponent, reason: "认输")
    }

    mutating func forceTurn(_ side: XiangqiSide) {
        guard case .ongoing = result else { return }
        currentTurn = side
    }

    // MARK: - 合法走法生成

    /// 伪合法走法（不含「走完后自己是否被将军」检查）
    func pseudoLegalMoves(from coord: XiangqiCoord) -> [XiangqiMove] {
        guard let p = piece(at: coord.row, col: coord.col) else { return [] }
        var result: [XiangqiMove] = []
        let targets = pseudoLegalTargets(for: p, at: coord)
        for t in targets {
            result.append(XiangqiMove(fromRow: coord.row, fromCol: coord.col,
                                      toRow: t.row, toCol: t.col,
                                      piece: p, captured: piece(at: t.row, col: t.col)))
        }
        return result
    }

    private func pseudoLegalTargets(for piece: XiangqiPiece, at coord: XiangqiCoord) -> [XiangqiCoord] {
        var out: [XiangqiCoord] = []
        let r = coord.row, c = coord.col
        func tryAdd(_ nr: Int, _ nc: Int) {
            guard nr >= 0, nr < Self.rows, nc >= 0, nc < Self.cols else { return }
            if let target = grid[nr][nc] {
                if target.side != piece.side { out.append(XiangqiCoord(row: nr, col: nc)) }
            } else {
                out.append(XiangqiCoord(row: nr, col: nc))
            }
        }

        switch piece.type {
        case .general:
            // 九宫直走一步
            for (dr, dc) in [(-1, 0), (1, 0), (0, -1), (0, 1)] {
                let nr = r + dr, nc = c + dc
                if piece.side.palaceRows.contains(nr), (3...5).contains(nc) { tryAdd(nr, nc) }
            }
            // 飞将：同列中间无子，可直取对方将
            if let oppG = generalPosition(for: piece.side.opponent), oppG.col == c {
                var blocked = false
                for rr in min(r, oppG.row) + 1..<max(r, oppG.row) {
                    if !isEmpty(rr, c) { blocked = true; break }
                }
                if !blocked { out.append(oppG) }
            }

        case .advisor:
            for (dr, dc) in [(-1, -1), (-1, 1), (1, -1), (1, 1)] {
                let nr = r + dr, nc = c + dc
                if piece.side.palaceRows.contains(nr), (3...5).contains(nc) { tryAdd(nr, nc) }
            }

        case .elephant:
            for (dr, dc) in [(-2, -2), (-2, 2), (2, -2), (2, 2)] {
                let nr = r + dr, nc = c + dc
                // 象不过河
                let staysHome = piece.side == .red ? nr >= 5 : nr <= 4
                guard staysHome, nr >= 0, nr < Self.rows, nc >= 0, nc < Self.cols else { continue }
                // 塞象眼
                if !isEmpty(r + dr / 2, c + dc / 2) { continue }
                tryAdd(nr, nc)
            }

        case .horse:
            for (dr, dc) in [(-2, -1), (-2, 1), (2, -1), (2, 1),
                             (-1, -2), (-1, 2), (1, -2), (1, 2)] {
                let nr = r + dr, nc = c + dc
                guard nr >= 0, nr < Self.rows, nc >= 0, nc < Self.cols else { continue }
                // 蹩马腿
                let legR = abs(dr) == 2 ? r + dr / 2 : r
                let legC = abs(dc) == 2 ? c + dc / 2 : c
                if !isEmpty(legR, legC) { continue }
                tryAdd(nr, nc)
            }

        case .chariot:
            for (dr, dc) in [(-1, 0), (1, 0), (0, -1), (0, 1)] {
                var nr = r + dr, nc = c + dc
                while nr >= 0, nr < Self.rows, nc >= 0, nc < Self.cols {
                    if let target = grid[nr][nc] {
                        if target.side != piece.side { out.append(XiangqiCoord(row: nr, col: nc)) }
                        break
                    }
                    out.append(XiangqiCoord(row: nr, col: nc))
                    nr += dr; nc += dc
                }
            }

        case .cannon:
            for (dr, dc) in [(-1, 0), (1, 0), (0, -1), (0, 1)] {
                var nr = r + dr, nc = c + dc
                var jumped = false
                while nr >= 0, nr < Self.rows, nc >= 0, nc < Self.cols {
                    if let target = grid[nr][nc] {
                        if jumped {
                            // 越过一个炮架后，遇到的第一个敌子可吃
                            if target.side != piece.side { out.append(XiangqiCoord(row: nr, col: nc)) }
                            break
                        } else {
                            // 第一个棋子作为炮架
                            jumped = true
                        }
                    } else if !jumped {
                        // 未越炮架前的空位可直接走；越过炮架后只找第一个可吃子，空位跳过
                        out.append(XiangqiCoord(row: nr, col: nc))
                    }
                    nr += dr; nc += dc
                }
            }

        case .soldier:
            tryAdd(r + piece.side.forward, c)
            let crossed = piece.side == .red ? r <= 4 : r >= 5
            if crossed {
                tryAdd(r, c - 1)
                tryAdd(r, c + 1)
            }
        }
        return out
    }

    /// 走法是否合法（走完后己方将不被将军）
    func isLegal(_ move: XiangqiMove) -> Bool {
        guard let p = piece(at: move.fromRow, col: move.fromCol), p == move.piece,
              move.captured == piece(at: move.toRow, col: move.toCol),
              move.captured?.side != p.side else { return false }
        var after = self
        after.grid[move.fromRow][move.fromCol] = nil
        after.grid[move.toRow][move.toCol] = p
        return !after.isInCheck(side: p.side)
    }

    /// side 是否被将军（对方任一伪合法走法可吃到其将，或将帅照面）
    func isInCheck(side: XiangqiSide) -> Bool {
        guard let g = generalPosition(for: side) else { return true }
        for r in 0..<Self.rows {
            for c in 0..<Self.cols {
                guard let p = grid[r][c], p.side == side.opponent else { continue }
                let targets = pseudoLegalTargets(for: p, at: XiangqiCoord(row: r, col: c))
                for t in targets where t == g { return true }
            }
        }
        return false
    }

    /// 生成 side 的全部合法走法
    func legalMoves(for side: XiangqiSide) -> [XiangqiMove] {
        var out: [XiangqiMove] = []
        for r in 0..<Self.rows {
            for c in 0..<Self.cols {
                guard let p = grid[r][c], p.side == side else { continue }
                for m in pseudoLegalMoves(from: XiangqiCoord(row: r, col: c)) where isLegal(m) {
                    out.append(m)
                }
            }
        }
        return out
    }

    /// 搜索专用：原地生成 side 的全部吃子合法着法（静态搜索用）
    mutating func legalCaptureMovesInPlace(for side: XiangqiSide) -> [XiangqiMove] {
        var out: [XiangqiMove] = []
        out.reserveCapacity(16)
        for r in 0..<Self.rows {
            for c in 0..<Self.cols {
                guard let p = grid[r][c], p.side == side else { continue }
                for m in pseudoLegalMoves(from: XiangqiCoord(row: r, col: c))
                where m.captured != nil {
                    if isLegalInPlace(m) { out.append(m) }
                }
            }
        }
        return out
    }

    // MARK: - 搜索辅助（原地落子/撤销，避免每个节点复制棋盘）

    /// 搜索专用：判断一步伪合法着法走完后己方是否被将军（原地落子再恢复）
    mutating func isLegalInPlace(_ move: XiangqiMove) -> Bool {
        let captured = grid[move.toRow][move.toCol]
        grid[move.fromRow][move.fromCol] = nil
        grid[move.toRow][move.toCol] = move.piece
        let inCheck = isInCheck(side: move.piece.side)
        grid[move.toRow][move.toCol] = captured
        grid[move.fromRow][move.fromCol] = move.piece
        return !inCheck
    }

    /// 搜索专用：原地生成 side 的全部合法着法（不复制棋盘）
    mutating func legalMovesInPlace(for side: XiangqiSide) -> [XiangqiMove] {
        var out: [XiangqiMove] = []
        out.reserveCapacity(48)
        for r in 0..<Self.rows {
            for c in 0..<Self.cols {
                guard let p = grid[r][c], p.side == side else { continue }
                for m in pseudoLegalMoves(from: XiangqiCoord(row: r, col: c)) {
                    if isLegalInPlace(m) { out.append(m) }
                }
            }
        }
        return out
    }

    // MARK: - 结果判定

    private mutating func updateResult() {
        // 对方无合法走法：被将军为「将死」，否则为「困毙」，均判我方胜
        let side = currentTurn
        if legalMoves(for: side).isEmpty {
            let reason = isInCheck(side: side) ? "将死" : "困毙"
            result = .win(side.opponent, reason: reason)
            return
        }
        if quietHalfMoves >= 120 || moves.count >= 300 {
            result = .draw
        }
    }
}

import XCTest
@testable import Gomoku

final class BoardTests: XCTestCase {

    func testInitialState() {
        let b = Board()
        XCTAssertEqual(b.currentTurn, .black)
        XCTAssertTrue(b.moves.isEmpty)
        XCTAssertEqual(b.stone(at: 7, col: 7), nil)
        XCTAssertEqual(b.emptyCells.count, 225)
    }

    func testAlternatingTurns() {
        var b = Board()
        XCTAssertTrue(b.place(row: 7, col: 7, stone: .black))
        XCTAssertEqual(b.currentTurn, .white)
        XCTAssertTrue(b.place(row: 7, col: 8, stone: .white))
        XCTAssertEqual(b.currentTurn, .black)
        XCTAssertFalse(b.place(row: 7, col: 8, stone: .black)) // 已占用
        XCTAssertFalse(b.place(row: 7, col: 9, stone: .white)) // 非当前回合
    }

    func testHorizontalWin() {
        var b = Board()
        for c in 3..<7 {
            XCTAssertTrue(b.place(row: 5, col: c, stone: .black))
            XCTAssertTrue(b.place(row: 6, col: c, stone: .white))
        }
        XCTAssertTrue(b.place(row: 5, col: 7, stone: .black))
        if case .win(let stone, let line) = b.result {
            XCTAssertEqual(stone, .black)
            XCTAssertEqual(line.count, 5)
        } else {
            XCTFail("应判黑棋横向五连获胜")
        }
    }

    func testVerticalWin() {
        var b = Board()
        for r in 2..<6 {
            XCTAssertTrue(b.place(row: r, col: 4, stone: .black))
            XCTAssertTrue(b.place(row: r, col: 5, stone: .white))
        }
        XCTAssertTrue(b.place(row: 6, col: 4, stone: .black))
        if case .win(let stone, _) = b.result { XCTAssertEqual(stone, .black) }
        else { XCTFail("应判黑棋纵向五连获胜") }
    }

    func testDiagonalWin() {
        var b = Board()
        // 主对角线 (2,2)...(6,6)
        for i in 0..<4 {
            XCTAssertTrue(b.place(row: 2 + i, col: 2 + i, stone: .black))
            XCTAssertTrue(b.place(row: 2 + i, col: 3 + i, stone: .white))
        }
        XCTAssertTrue(b.place(row: 6, col: 6, stone: .black))
        if case .win(let stone, _) = b.result { XCTAssertEqual(stone, .black) }
        else { XCTFail("应判黑棋斜向五连获胜") }
    }

    func testAntiDiagonalWin() {
        var b = Board()
        for i in 0..<4 {
            XCTAssertTrue(b.place(row: 2 + i, col: 8 - i, stone: .black))
            XCTAssertTrue(b.place(row: 2 + i, col: 9 - i, stone: .white))
        }
        XCTAssertTrue(b.place(row: 6, col: 4, stone: .black))
        if case .win(let stone, _) = b.result { XCTAssertEqual(stone, .black) }
        else { XCTFail("应判黑棋反对角五连获胜") }
    }

    func testSixInARowAlsoWins() {
        var b = Board()
        for c in 0..<5 {
            XCTAssertTrue(b.place(row: 0, col: c, stone: .black))
            XCTAssertTrue(b.place(row: 1, col: c, stone: .white))
        }
        XCTAssertTrue(b.place(row: 0, col: 5, stone: .black))
        if case .win(let stone, _) = b.result { XCTAssertEqual(stone, .black) }
        else { XCTFail("长连也应判胜（休闲规则）") }
    }

    func testUndo() {
        var b = Board()
        _ = b.place(row: 7, col: 7, stone: .black)
        _ = b.place(row: 7, col: 8, stone: .white)
        XCTAssertTrue(b.undo(steps: 2))
        XCTAssertEqual(b.moves.count, 0)
        XCTAssertEqual(b.currentTurn, .black)
        XCTAssertEqual(b.stone(at: 7, col: 7), nil)
    }

    func testResign() {
        var b = Board()
        b.resign(by: .black)
        if case .win(let stone, _) = b.result { XCTAssertEqual(stone, .white) }
        else { XCTFail("黑棋认输应判白棋胜") }
    }

    func testRebuildFromMoves() {
        var b = Board()
        _ = b.place(row: 7, col: 7, stone: .black)
        _ = b.place(row: 7, col: 8, stone: .white)
        _ = b.place(row: 8, col: 7, stone: .black)
        let rebuilt = Board(moves: b.moves)
        XCTAssertEqual(rebuilt.moves, b.moves)
        XCTAssertEqual(rebuilt.currentTurn, b.currentTurn)
        XCTAssertEqual(rebuilt.stone(at: 8, col: 7), .black)
    }
}

import XCTest
@testable import Gomoku

final class AITests: XCTestCase {

    func testEmptyBoardPlaysCenter() {
        let b = Board()
        for diff in AIDifficulty.allCases {
            let move = GomokuAI.bestMove(for: .black, on: b, difficulty: diff)
            XCTAssertEqual(move, BoardCoord(row: 7, col: 7), "\(diff.rawValue) 空盘应落中心")
        }
    }

    func testAllDifficultiesTakeImmediateWin() {
        // 黑棋横向已有 4 子 (5,3)-(5,6)，应落 (5,7) 或 (5,2) 直接成五
        var b = Board()
        for c in 3..<6 {
            _ = b.place(row: 5, col: c, stone: .black)
            _ = b.place(row: 10, col: c, stone: .white)
        }
        _ = b.place(row: 5, col: 6, stone: .black)
        for diff in AIDifficulty.allCases {
            guard let move = GomokuAI.bestMove(for: .black, on: b, difficulty: diff) else {
                XCTFail("\(diff.rawValue) 应给出落点"); continue
            }
            var test = b
            test.placeForced(row: move.row, col: move.col, stone: .black)
            XCTAssertNotNil(test.winningLine(fromRow: move.row, col: move.col, stone: .black),
                            "\(diff.rawValue) 应一步成五，实际落 (\(move.row),\(move.col))")
        }
    }

    func testAllDifficultiesBlockOpponentWin() {
        // 白棋横向已有 4 子 (5,3)-(5,6)（轮到黑），黑必须堵 (5,2) 或 (5,7)
        var b = Board()
        for c in 3..<6 {
            _ = b.place(row: 10, col: c, stone: .black)
            _ = b.place(row: 5, col: c, stone: .white)
        }
        _ = b.place(row: 0, col: 0, stone: .black) // 轮到黑，先补一手无关位置
        _ = b.place(row: 5, col: 6, stone: .white)
        XCTAssertEqual(b.currentTurn, .black)
        for diff in AIDifficulty.allCases {
            guard let move = GomokuAI.bestMove(for: .black, on: b, difficulty: diff) else {
                XCTFail("\(diff.rawValue) 应给出落点"); continue
            }
            XCTAssertTrue(move.row == 5 && (move.col == 2 || move.col == 7),
                          "\(diff.rawValue) 应堵白棋成五，实际落 (\(move.row),\(move.col))")
        }
    }

    func testReturnsValidEmptyCell() {
        var b = Board()
        _ = b.place(row: 7, col: 7, stone: .black)
        _ = b.place(row: 7, col: 8, stone: .white)
        for diff in AIDifficulty.allCases {
            for stone in [Stone.black, .white] {
                guard let move = GomokuAI.bestMove(for: stone, on: b, difficulty: diff) else {
                    XCTFail("应给出落点"); continue
                }
                XCTAssertTrue(move.row >= 0 && move.row < Board.size)
                XCTAssertTrue(move.col >= 0 && move.col < Board.size)
                XCTAssertTrue(b.isEmpty(move.row, move.col), "不能落在已有棋子上")
            }
        }
    }

    /// 按黑白交替合法落子构造局面，最终轮到黑棋
    private func makeBoard(black: [(Int, Int)], white: [(Int, Int)]) -> Board {
        var b = Board()
        for i in 0..<max(black.count, white.count) {
            if i < black.count { _ = b.place(row: black[i].0, col: black[i].1, stone: .black) }
            if i < white.count { _ = b.place(row: white[i].0, col: white[i].1, stone: .white) }
        }
        return b
    }

    func testMediumAndAboveDefendLiveThree() {
        // 白棋活三 (5,5)-(5,7)，两端 (5,4)/(5,8) 空；黑不堵则白成活四必胜
        let b = makeBoard(black: [(9, 9), (9, 10), (0, 0)],
                          white: [(5, 5), (5, 6), (5, 7)])
        XCTAssertEqual(b.currentTurn, .black)
        for diff in [AIDifficulty.medium, .hard, .master, .grandmaster] {
            let move = GomokuAI.bestMove(for: .black, on: b, difficulty: diff)
            XCTAssertTrue(move == BoardCoord(row: 5, col: 4) || move == BoardCoord(row: 5, col: 8),
                          "\(diff.rawValue) 必须堵白棋活三，实际落 \(String(describing: move))")
        }
    }

    func testAllDifficultiesBlockOpenFour() {
        // 白棋冲四 (5,4)-(5,7)，黑必须堵 (5,3) 或 (5,8)
        let b = makeBoard(black: [(9, 9), (9, 10), (0, 0), (0, 2)],
                          white: [(5, 4), (5, 5), (5, 6), (5, 7)])
        XCTAssertEqual(b.currentTurn, .black)
        for diff in AIDifficulty.allCases {
            let move = GomokuAI.bestMove(for: .black, on: b, difficulty: diff)
            XCTAssertTrue(move == BoardCoord(row: 5, col: 3) || move == BoardCoord(row: 5, col: 8),
                          "\(diff.rawValue) 必须堵白棋冲四，实际落 \(String(describing: move))")
        }
    }

    /// 跳冲四成五：黑棋 (5,3)(5,4)(5,6)(5,7)，落 (5,5) 填补跳空即连五，全档必须抓住
    func testJumpFourWin() {
        let b = makeBoard(black: [(5, 3), (5, 4), (5, 6), (5, 7)],
                          white: [(10, 0), (10, 1), (10, 2), (10, 3)])
        XCTAssertEqual(b.currentTurn, .black)
        for diff in AIDifficulty.allCases {
            let move = GomokuAI.bestMove(for: .black, on: b, difficulty: diff)
            XCTAssertEqual(move, BoardCoord(row: 5, col: 5), "\(diff.rawValue) 应填补跳空成五")
        }
    }

    /// 跳冲四防守：白棋 (5,3)(5,4)(5,6)(5,7)，黑必须堵跳空 (5,5)，否则白下一手成五
    func testBlockJumpFour() {
        // 黑棋分散放置，避免自己也有一步成五抢先
        let b = makeBoard(black: [(10, 0), (10, 2), (10, 4), (10, 6)],
                          white: [(5, 3), (5, 4), (5, 6), (5, 7)])
        XCTAssertEqual(b.currentTurn, .black)
        for diff in [AIDifficulty.medium, .hard, .master, .grandmaster] {
            let move = GomokuAI.bestMove(for: .black, on: b, difficulty: diff)
            XCTAssertEqual(move, BoardCoord(row: 5, col: 5), "\(diff.rawValue) 应堵白棋跳冲四")
        }
    }

    /// 跳活三防守：白棋 (5,5)(5,6)(5,8) 成跳活三，填 (5,7) 即活四，中高档应提前封堵
    func testBlockJumpLiveThree() {
        let b = makeBoard(black: [(10, 0), (10, 1), (10, 2)],
                          white: [(5, 5), (5, 6), (5, 8)])
        XCTAssertEqual(b.currentTurn, .black)
        for diff in [AIDifficulty.medium, .hard, .master, .grandmaster] {
            let move = GomokuAI.bestMove(for: .black, on: b, difficulty: diff)
            XCTAssertTrue(move == BoardCoord(row: 5, col: 7) || move == BoardCoord(row: 5, col: 4)
                            || move == BoardCoord(row: 5, col: 9),
                          "\(diff.rawValue) 应封堵白棋跳活三，实际落 \(String(describing: move))")
        }
    }

    func testMessageCodecRoundTrip() {
        let messages: [GameMessage] = [
            .move(row: 7, col: 7, stone: .black),
            .undoRequest,
            .undoAccept(steps: 2),
            .restartRequest,
            .restartAccept,
            .resign(stone: .white),
            .sync(moves: [Move(row: 7, col: 7, stone: .black)], turn: .white),
            .role(stone: .black),
            .decline("对方拒绝了悔棋"),
            .notice("对手已断开")
        ]
        for m in messages {
            guard let data = MessageCodec.encode(m) else {
                XCTFail("编码失败: \(m)"); continue
            }
            XCTAssertEqual(MessageCodec.decode(data), m, "解码应与原消息一致")
        }
    }
}

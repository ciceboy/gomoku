import XCTest
@testable import Gomoku

final class TwentyFourTests: XCTestCase {

    func testSolverKnownCases() {
        XCTAssertNotNil(TwentyFourSolver.solution(for: [3, 3, 8, 8]), "3 3 8 8 有分数解")
        XCTAssertNotNil(TwentyFourSolver.solution(for: [1, 2, 3, 4]))
        XCTAssertNotNil(TwentyFourSolver.solution(for: [1, 5, 5, 5]))
        XCTAssertNil(TwentyFourSolver.solution(for: [1, 1, 1, 1]), "1 1 1 1 无解")
    }

    func testEvaluatorFractionAndPrecedence() {
        // 8 ÷ (3 - 8 ÷ 3) = 24
        let fraction: [TwentyFourToken] = [
            .number(8), .op("/"), .open,
            .number(3), .op("-"), .number(8), .op("/"), .number(3),
            .close
        ]
        XCTAssertEqual(TwentyFourExpression.evaluate(fraction), TwentyFourRational(24))

        // 2 + 3 * 4 = 14（先乘后加）
        let precedence: [TwentyFourToken] = [.number(2), .op("+"), .number(3), .op("*"), .number(4)]
        XCTAssertEqual(TwentyFourExpression.evaluate(precedence), TwentyFourRational(14))

        // 除以 0 返回 nil
        let divZero: [TwentyFourToken] = [
            .number(1), .op("/"), .open, .number(2), .op("-"), .number(2), .close
        ]
        XCTAssertNil(TwentyFourExpression.evaluate(divZero))
    }

    func testValidator() {
        let puzzle = TwentyFourPuzzle(numbers: [1, 2, 3, 4])
        let ok: [TwentyFourToken] = [
            .number(1), .op("*"), .number(2), .op("*"), .number(3), .op("*"), .number(4)
        ]
        XCTAssertEqual(TwentyFourValidator.check(tokens: ok, puzzle: puzzle), .correct)

        // 用了 3 两次、没用 4
        let wrongNumbers: [TwentyFourToken] = [
            .open, .number(1), .op("+"), .number(2), .op("+"), .number(3), .close, .op("*"), .number(3)
        ]
        XCTAssertEqual(TwentyFourValidator.check(tokens: wrongNumbers, puzzle: puzzle), .notUsingNumbers)

        let not24: [TwentyFourToken] = [
            .number(1), .op("+"), .number(2), .op("+"), .number(3), .op("+"), .number(4)
        ]
        XCTAssertEqual(TwentyFourValidator.check(tokens: not24, puzzle: puzzle), .notTwentyFour)

        let incomplete: [TwentyFourToken] = [.number(1), .number(2), .number(3), .number(4)]
        XCTAssertEqual(TwentyFourValidator.check(tokens: incomplete, puzzle: puzzle), .invalidExpression)
    }

    func testPuzzleGenerationRangeUniqueAndSolvable() {
        let a = TwentyFourPuzzleFactory.makePuzzles(seed: 20261226, count: 10)
        let b = TwentyFourPuzzleFactory.makePuzzles(seed: 20261226, count: 10)
        XCTAssertEqual(a, b, "同一种子应生成相同题目")
        XCTAssertEqual(a.count, 10)

        var seen = Set<String>()
        for p in a {
            XCTAssertEqual(p.numbers.count, 4)
            for n in p.numbers {
                XCTAssertTrue((1...10).contains(n), "数字应在 1~10 之间")
            }
            XCTAssertNotNil(TwentyFourSolver.solution(for: p.numbers), "每题必须有解")
            let key = p.numbers.sorted().map(String.init).joined(separator: ",")
            XCTAssertTrue(seen.insert(key).inserted, "同一轮不应出现重复题目")
        }
    }

    func testMessageCodecWithTwentyFourState() {
        let state = TwentyFourNetState(mode: .buzz, seed: 42, questionIndex: 3, phase: .secondChance,
                                       actingPlayer: .guest, hostScore: 2, guestScore: 1,
                                       hostCompleted: 0, guestCompleted: 0, winner: nil)
        let messages: [GameMessage] = [
            .tfReady,
            .tfState(state),
            .tfProgress(completed: 4),
            .tfBuzz(question: 2),
            .tfAnswer(question: 2, correct: true),
            .tfRematchRequest
        ]
        for m in messages {
            guard let data = MessageCodec.encode(m) else {
                XCTFail("编码失败: \(m)")
                continue
            }
            XCTAssertEqual(MessageCodec.decode(data), m)
        }
    }

    func testGameKindTwentyFour() {
        XCTAssertEqual(GameKind.twentyFour.serviceType, "twentyfour-bt")
        XCTAssertEqual(GameKind.twentyFour.bonjourService, "_twentyfour-bt._tcp")
    }
}

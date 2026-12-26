import XCTest
@testable import Gomoku

final class TwentyFourTests: XCTestCase {

    func testSolverKnownCasesByMode() {
        XCTAssertNotNil(TwentyFourSolver.solution(for: [1, 2, 3, 4], calcMode: .integer))
        XCTAssertNotNil(TwentyFourSolver.solution(for: [1, 2, 3, 4], calcMode: .fraction))

        // 3 3 8 8 只有分数解 8 ÷ (3 − 8 ÷ 3)
        XCTAssertNotNil(TwentyFourSolver.solution(for: [3, 3, 8, 8], calcMode: .fraction))
        XCTAssertNil(TwentyFourSolver.solution(for: [3, 3, 8, 8], calcMode: .integer),
                     "整数模式不应给出含分数的解")

        // 1 5 5 5 只有分数解 5 × (5 − 1 ÷ 5)
        XCTAssertNotNil(TwentyFourSolver.solution(for: [1, 5, 5, 5], calcMode: .fraction))
        XCTAssertNil(TwentyFourSolver.solution(for: [1, 5, 5, 5], calcMode: .integer),
                     "整数模式不应给出含分数的解")

        XCTAssertNil(TwentyFourSolver.solution(for: [1, 1, 1, 1], calcMode: .fraction))
        XCTAssertNil(TwentyFourSolver.solution(for: [1, 1, 1, 1], calcMode: .integer))
    }

    func testEvaluatorFractionAndIntegerModes() throws {
        // 8 ÷ (3 - 8 ÷ 3) = 24：分数模式通过，整数模式报非整数
        let fraction: [TwentyFourToken] = [
            .number(8), .op("/"), .open,
            .number(3), .op("-"), .number(8), .op("/"), .number(3),
            .close
        ]
        XCTAssertEqual(try TwentyFourExpression.evaluate(fraction, allowFractions: true),
                       TwentyFourRational(24))
        XCTAssertThrowsError(try TwentyFourExpression.evaluate(fraction, allowFractions: false)) { error in
            XCTAssertEqual(error as? TwentyFourEvalError, TwentyFourEvalError.notInteger)
        }

        // 2 + 3 * 4 = 14（先乘后加）
        let precedence: [TwentyFourToken] = [.number(2), .op("+"), .number(3), .op("*"), .number(4)]
        XCTAssertEqual(try TwentyFourExpression.evaluate(precedence, allowFractions: false),
                       TwentyFourRational(14))

        // 8 ÷ 2 = 4：两种模式均可
        let exactDiv: [TwentyFourToken] = [.number(8), .op("/"), .number(2)]
        XCTAssertEqual(try TwentyFourExpression.evaluate(exactDiv, allowFractions: false),
                       TwentyFourRational(4))

        // 7 ÷ 2 在整数模式下拒绝
        let nonExactDiv: [TwentyFourToken] = [.number(7), .op("/"), .number(2)]
        XCTAssertThrowsError(try TwentyFourExpression.evaluate(nonExactDiv, allowFractions: false)) { error in
            XCTAssertEqual(error as? TwentyFourEvalError, TwentyFourEvalError.notInteger)
        }

        // 除以 0 报错
        let divZero: [TwentyFourToken] = [
            .number(1), .op("/"), .open, .number(2), .op("-"), .number(2), .close
        ]
        XCTAssertThrowsError(try TwentyFourExpression.evaluate(divZero, allowFractions: true)) { error in
            XCTAssertEqual(error as? TwentyFourEvalError, TwentyFourEvalError.divisionByZero)
        }
    }

    func testValidatorBothModes() {
        let puzzle = TwentyFourPuzzle(numbers: [1, 2, 3, 4])
        let ok: [TwentyFourToken] = [
            .number(1), .op("*"), .number(2), .op("*"), .number(3), .op("*"), .number(4)
        ]
        XCTAssertEqual(TwentyFourValidator.check(tokens: ok, puzzle: puzzle, calcMode: .integer), .correct)
        XCTAssertEqual(TwentyFourValidator.check(tokens: ok, puzzle: puzzle, calcMode: .fraction), .correct)

        // 用了 3 两次、没用 4
        let wrongNumbers: [TwentyFourToken] = [
            .open, .number(1), .op("+"), .number(2), .op("+"), .number(3), .close, .op("*"), .number(3)
        ]
        XCTAssertEqual(TwentyFourValidator.check(tokens: wrongNumbers, puzzle: puzzle, calcMode: .integer),
                       .notUsingNumbers)

        let not24: [TwentyFourToken] = [
            .number(1), .op("+"), .number(2), .op("+"), .number(3), .op("+"), .number(4)
        ]
        XCTAssertEqual(TwentyFourValidator.check(tokens: not24, puzzle: puzzle, calcMode: .integer),
                       .notTwentyFour)

        let incomplete: [TwentyFourToken] = [.number(1), .number(2), .number(3), .number(4)]
        XCTAssertEqual(TwentyFourValidator.check(tokens: incomplete, puzzle: puzzle, calcMode: .integer),
                       .invalidExpression)

        // 3 3 8 8 的分数解：分数模式判对，整数模式提示只能整数
        let fracPuzzle = TwentyFourPuzzle(numbers: [3, 3, 8, 8])
        let fracTokens: [TwentyFourToken] = [
            .number(8), .op("/"), .open,
            .number(3), .op("-"), .number(8), .op("/"), .number(3),
            .close
        ]
        XCTAssertEqual(TwentyFourValidator.check(tokens: fracTokens, puzzle: fracPuzzle, calcMode: .fraction),
                       .correct)
        XCTAssertEqual(TwentyFourValidator.check(tokens: fracTokens, puzzle: fracPuzzle, calcMode: .integer),
                       .notInteger)
    }

    func testPuzzleGenerationByMode() {
        for calcMode in [TwentyFourCalcMode.integer, .fraction] {
            let a = TwentyFourPuzzleFactory.makePuzzles(seed: 20261226, count: 10, calcMode: calcMode)
            let b = TwentyFourPuzzleFactory.makePuzzles(seed: 20261226, count: 10, calcMode: calcMode)
            XCTAssertEqual(a, b, "\(calcMode.rawValue) 同一种子应生成相同题目")
            XCTAssertEqual(a.count, 10)

            var seen = Set<String>()
            for p in a {
                XCTAssertEqual(p.numbers.count, 4)
                for n in p.numbers {
                    XCTAssertTrue((1...10).contains(n), "数字应在 1~10 之间")
                }
                XCTAssertNotNil(TwentyFourSolver.solution(for: p.numbers, calcMode: calcMode),
                                "\(calcMode.rawValue) 模式下每题必须有解")
                let key = p.numbers.sorted().map(String.init).joined(separator: ",")
                XCTAssertTrue(seen.insert(key).inserted, "同一轮不应出现重复题目")
            }
        }
    }

    // MARK: - 分部计算

    func testStepMergeRespectsIntegerAndFractionRules() throws {
        let intTerms = TwentyFourStepEngine.initialTerms(for: [8, 4, 3, 6])
        // 8 ÷ 4 = 2，整数模式可整除
        let half = try TwentyFourStepEngine.merge(intTerms[0], intTerms[1], op: "/", calcMode: .integer)
        XCTAssertEqual(half.value, TwentyFourRational(2))
        XCTAssertEqual(half.displayValue, "2")
        XCTAssertEqual(half.leafCount, 2)

        // 3 ÷ 6 在整数模式被拒绝，分数模式约分为 1/2
        XCTAssertThrowsError(try TwentyFourStepEngine.merge(intTerms[2], intTerms[3], op: "/", calcMode: .integer)) { error in
            XCTAssertEqual(error as? TwentyFourStepError, TwentyFourStepError.notInteger)
        }
        let frac = try TwentyFourStepEngine.merge(intTerms[2], intTerms[3], op: "/", calcMode: .fraction)
        XCTAssertEqual(frac.displayValue, "1/2")
        XCTAssertEqual(frac.value, TwentyFourRational(1, 2))

        // 除以 0 两种模式都拒绝
        let zero = try TwentyFourStepEngine.merge(intTerms[1], intTerms[1], op: "-", calcMode: .integer)
        XCTAssertThrowsError(try TwentyFourStepEngine.merge(intTerms[0], zero, op: "/", calcMode: .fraction)) { error in
            XCTAssertEqual(error as? TwentyFourStepError, TwentyFourStepError.divisionByZero)
        }
    }

    func testStepByStepFractionSolutionAndFinalCheck() throws {
        // 8 ÷ (3 − 8 ÷ 3) = 24 分步完成（分数模式）
        let puzzle = TwentyFourPuzzle(numbers: [3, 3, 8, 8])
        var terms = TwentyFourStepEngine.initialTerms(for: puzzle.numbers)
        // [3, 3, 8, 8]：取一个 8 和一个 3 做 8 ÷ 3
        let d = try TwentyFourStepEngine.merge(terms[2], terms[0], op: "/", calcMode: .fraction)
        XCTAssertEqual(d.displayValue, "8/3")
        terms = [terms[1], terms[3], d]
        // 3 − 8/3 = 1/3
        let e = try TwentyFourStepEngine.merge(terms[0], terms[2], op: "-", calcMode: .fraction)
        XCTAssertEqual(e.value, TwentyFourRational(1, 3))
        terms = [terms[1], e]
        // 8 ÷ 1/3 = 24
        let f = try TwentyFourStepEngine.merge(terms[0], terms[1], op: "/", calcMode: .fraction)
        XCTAssertEqual(f.value, TwentyFourRational(24))
        XCTAssertEqual(TwentyFourStepEngine.checkFinal(terms: [f], puzzle: puzzle), .correct)
    }

    func testStepFinalCheckRejectsNotTwentyFour() throws {
        let puzzle = TwentyFourPuzzle(numbers: [1, 2, 3, 4])
        var terms = TwentyFourStepEngine.initialTerms(for: puzzle.numbers)
        // 1+2=3, 3+3=6, 6+4=10
        let t1 = try TwentyFourStepEngine.merge(terms[0], terms[1], op: "+", calcMode: .integer)
        terms = [t1, terms[2], terms[3]]
        let t2 = try TwentyFourStepEngine.merge(terms[0], terms[1], op: "+", calcMode: .integer)
        terms = [t2, terms[2]]
        let t3 = try TwentyFourStepEngine.merge(terms[0], terms[1], op: "+", calcMode: .integer)
        XCTAssertEqual(t3.displayValue, "10")
        XCTAssertEqual(TwentyFourStepEngine.checkFinal(terms: [t3], puzzle: puzzle), .notTwentyFour)
        XCTAssertEqual(TwentyFourStepEngine.checkFinal(terms: terms, puzzle: puzzle), .invalidExpression)
    }

    func testMessageCodecWithTwentyFourState() {
        let state = TwentyFourNetState(mode: .buzz, calcMode: .integer, seed: 42, questionIndex: 3,
                                       phase: .secondChance, actingPlayer: .guest,
                                       hostScore: 2, guestScore: 1,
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

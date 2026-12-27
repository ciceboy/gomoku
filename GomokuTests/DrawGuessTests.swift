import XCTest
@testable import Gomoku

final class DrawGuessTests: XCTestCase {

    func testWordBankNonEmptyAndUnique() {
        XCTAssertGreaterThan(DrawGuessWordBank.words.count, 80)
        XCTAssertEqual(Set(DrawGuessWordBank.words).count, DrawGuessWordBank.words.count)
    }

    func testDrawExcludesUsedWords() {
        var rng = SystemRandomNumberGenerator()
        let used = Set(DrawGuessWordBank.words.dropLast())
        let only = DrawGuessWordBank.words.last!
        XCTAssertEqual(DrawGuessWordBank.draw(excluding: used, using: &rng), only)
    }

    func testGuessMatchingNormalizes() {
        XCTAssertTrue(DrawGuessRules.isCorrect(guess: " 熊猫 ", word: "熊猫"))
        XCTAssertTrue(DrawGuessRules.isCorrect(guess: "熊 猫！", word: "熊猫"))
        XCTAssertFalse(DrawGuessRules.isCorrect(guess: "猫", word: "熊猫"))
        XCTAssertFalse(DrawGuessRules.isCorrect(guess: "  ", word: "熊猫"))
    }

    func testGuessScoreIncludesTimeBonus() {
        XCTAssertEqual(DrawGuessRules.guessScore(secondsLeft: 90), 19)
        XCTAssertEqual(DrawGuessRules.guessScore(secondsLeft: 0), 10)
        XCTAssertEqual(DrawGuessRules.guessScore(secondsLeft: -5), 10)
    }

    func testStrokeMessageRoundTrip() {
        let stroke = DrawStroke(id: UUID(),
                                points: [DrawPoint(x: 0.1, y: 0.2), DrawPoint(x: 0.3, y: 0.4)],
                                colorIndex: 1, width: 0.012)
        let decoded = MessageCodec.decode(MessageCodec.encode(.dgStroke(stroke))!)
        XCTAssertEqual(decoded, GameMessage.dgStroke(stroke))
    }

    func testStateMessageRoundTrip() {
        var state = DrawGuessState()
        state.phase = .drawing
        state.word = "长颈鹿"
        state.hostScore = 19
        state.guesses = [DrawGuessEntry(id: UUID(), text: "鹿", correct: false, byHost: false)]
        let decoded = MessageCodec.decode(MessageCodec.encode(.dgState(state))!)
        XCTAssertEqual(decoded, GameMessage.dgState(state))
    }

    func testGameKindDrawGuess() {
        XCTAssertEqual(GameKind.drawGuess.displayName, "你画我猜")
        XCTAssertEqual(GameKind.drawGuess.serviceType, "drawguess-bt")
    }
}

import XCTest
@testable import FlowCore

final class CopyingGeneratorTests: XCTestCase {
    func testGuessesHowTheTextGoesOn() {
        // "hey , um , are you free" and the end of the answer.
        var guesser = Guesser(text: [1, 2, 3, 2, 4, 5, 6, 0])
        XCTAssertEqual(guesser.guess(after: [], atMost: 3), [1, 2, 3])
        guesser.advance(2)
        // "um ," was left out: goes on after ", are".
        XCTAssertEqual(guesser.guess(after: [1, 2, 4], atMost: 9), [5, 6, 0])
        // A word that isn't in the text, then back to it.
        XCTAssertEqual(guesser.guess(after: [1, 2, 4, 9], atMost: 9), [])
        XCTAssertEqual(guesser.guess(after: [1, 2, 4, 9, 5, 6], atMost: 9), [0])
        guesser.advance(1)
        XCTAssertEqual(guesser.guess(after: [5, 6, 0], atMost: 9), [])
    }

    func testGoesOnFromTheRightOneOfTwoSameWords() {
        // "the cat and the dog and the cat ran"
        var guesser = Guesser(text: [1, 2, 3, 1, 4, 3, 1, 2, 5, 0])
        XCTAssertEqual(guesser.guess(after: [], atMost: 7), [1, 2, 3, 1, 4, 3, 1])
        guesser.advance(7)
        XCTAssertEqual(guesser.guess(after: [1, 2, 3, 1, 4, 3, 1, 2], atMost: 9), [5, 0])
    }

    /// Guessing must only change the speed. Needs the cleanup model that LocalFlow downloads.
    func testGuessingGivesTheSameAnswers() async throws {
        try XCTSkipUnless(
            FileManager.default.fileExists(atPath: Paths.cleanupModel.appendingPathComponent("config.json").path),
            "The cleanup model isn't installed")
        func answers(longestGuess: Int) async throws -> [String?] {
            let model = LocalModel(
                folder: Paths.cleanupModel, warmUp: CleanupPolicy.prompt(transcript: "Um, hello.", appName: nil),
                idleSeconds: 60, longestGuess: longestGuess)
            var answers: [String?] = []
            for (text, app) in [
                ("Hey, um, are you free tomorrow around 6?", nil),
                ("Let's meet on Tuesday, no wait, Wednesday at the coffee shop.", "Slack"),
                ("We should cancel the trip. Scratch that. Book the hotel.", nil),
                ("um so like I was thinking uh maybe we could just you know try the other version first", "Mail"),
                ("First we need to update the readme. Second we need to fix the login bug. Third we need to ship it.", nil),
                ("I went to the store and then I went to the bank and then I went to the store again.", nil),
                ("Hola, ¿cómo estás? Nos vemos mañana a las cinco.", "Messages"),
            ] {
                answers.append(try await model.answer(
                    CleanupPolicy.prompt(transcript: text, appName: app), maxTokens: 200, seconds: 30))
            }
            // Out of room is no answer, not half of one.
            answers.append(try await model.answer(
                CleanupPolicy.prompt(transcript: "This sentence is longer than that.", appName: nil), maxTokens: 3, seconds: 30))
            await model.unload()
            return answers
        }
        let slow = try await answers(longestGuess: 0)
        let fast = try await answers(longestGuess: 24)
        XCTAssertEqual(slow, fast)
        XCTAssertFalse(slow.dropLast().contains(nil))
        XCTAssertEqual(slow.last, .some(nil))
    }
}

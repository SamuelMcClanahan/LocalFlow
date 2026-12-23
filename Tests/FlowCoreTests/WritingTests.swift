import XCTest
@testable import FlowCore

final class WritingTests: XCTestCase {
    func testStyles() {
        let text = "Hey, are you free on Wednesday? I think the API works, but Sara should check it. Let's ship it."
        XCTAssertEqual(WritingStyle.formal.apply(to: text), text)
        XCTAssertEqual(
            WritingStyle.relaxed.apply(to: text),
            "Hey are you free on Wednesday? I think the API works but Sara should check it. Let's ship it")
        XCTAssertEqual(
            WritingStyle.casual.apply(to: text),
            "hey are you free on wednesday? i think the API works but sara should check it. let's ship it")
    }

    func testCasualKeepsWhatCarriesMeaning() {
        let casual = WritingStyle.casual
        XCTAssertEqual(casual.apply(to: "Buy eggs, milk, and bread."), "buy eggs, milk, and bread")
        XCTAssertEqual(casual.apply(to: "It costs $1,200 in the US, OK?"), "it costs $1,200 in the US ok?")
        XCTAssertEqual(casual.apply(to: "Meet me at 5 p.m."), "meet me at 5 p.m.")
        XCTAssertEqual(casual.apply(to: "Well..."), "well...")
        XCTAssertEqual(casual.apply(to: "So, count 1, 2, 3."), "so count 1, 2, 3")
        XCTAssertEqual(casual.apply(to: "- Fix the PRs.\n- Update v2.0."), "- fix the PRs\n- update v2.0")
        XCTAssertEqual(casual.apply(to: "That's Émile's idea, right?"), "that's émile's idea right?")
    }

    func testSpellsSplitAndSoundAlikeNames() {
        let names = Names(["LocalFlow", "SideStore", "LiveContainer"])
        XCTAssertEqual(names.spell("Deep Seek and deepseek, on git hub."), "DeepSeek and DeepSeek, on GitHub.")
        XCTAssertEqual(names.spell("Open clawed code on the local flow repo."), "Open Claude Code on the LocalFlow repo.")
        XCTAssertEqual(names.spell("Side Store's Live container"), "SideStore's LiveContainer")
        XCTAssertEqual(names.spell("claude's idea"), "Claude's idea")
        for ordinary in ["He clawed at the door.", "Look deep, seek help.", "I called about the codecs."] {
            XCTAssertEqual(names.spell(ordinary), ordinary)
        }
    }

    func testRespellsAWordHeardAsAName() {
        let names = Names(["Sara", "Dan"])
        XCTAssertEqual(names.spell("It is cheaper than Cloud, but ask Sarah."), "It is cheaper than Claude, but ask Sara.")
        for other in ["We use Google Cloud for it.", "I put it in the Cloud today.", "Cloud Run is fine.", "Ask Don or Clyde.", "Clouds. Cloud is down."] {
            XCTAssertEqual(names.spell(other), other)
        }
    }

    func testNamesAreFastInLongText() {
        let names = Names([])
        let text = String(repeating: "I asked cloud to fix the deep seek code, then went out for a walk. ", count: 45)
        let start = Date()
        XCTAssertTrue(names.spell(text).hasPrefix("I asked cloud to fix the DeepSeek code"))
        XCTAssertEqual(names.soundingLike(text), ["DeepSeek", "Claude"])
        XCTAssertLessThan(Date().timeIntervalSince(start), 1)
        print("names took \(Date().timeIntervalSince(start)) s for \(text.count) characters")
    }

    func testFindsNamesByTheirSound() {
        let names = Names(["Siobhan"])
        XCTAssertEqual(names.soundingLike("Can cloud fix this?"), ["Claude"])
        XCTAssertEqual(names.soundingLike("Ask codecs or code X."), ["Codex"])
        XCTAssertEqual(names.soundingLike("Anthropix made it."), ["Anthropic"])
        for ordinary in ["I called Sara because it was cold.", "Push the side store update.", "See you on Wednesday at three."] {
            XCTAssertEqual(names.soundingLike(ordinary), [], ordinary)
        }
    }
}

import XCTest
@testable import FlowCore

final class FlowCoreTests: XCTestCase {
    func testHoldFinishes() {
        var m = HotkeyMachine()
        XCTAssertEqual(m.handle(.keyDown, at: 0), .start)
        XCTAssertEqual(m.handle(.keyUp, at: 1), .finish)
    }

    func testDoubleTapLocksUntilNextTap() {
        var m = HotkeyMachine()
        XCTAssertEqual(m.handle(.keyDown, at: 0), .start)
        XCTAssertEqual(m.handle(.keyUp, at: 0.1), .waitForSecondTap)
        XCTAssertEqual(m.handle(.keyDown, at: 0.2), .lock)
        XCTAssertNil(m.handle(.keyUp, at: 0.3))
        XCTAssertNil(m.handle(.otherKey, at: 2))
        XCTAssertNil(m.handle(.tapExpired, at: 2))
        XCTAssertEqual(m.handle(.keyDown, at: 5), .finish)
        XCTAssertNil(m.handle(.keyUp, at: 5.1))
        XCTAssertEqual(m.handle(.keyDown, at: 6), .start)
    }

    func testSingleTapShortcutAndEscapeCancel() {
        var m = HotkeyMachine()
        _ = m.handle(.keyDown, at: 0)
        _ = m.handle(.keyUp, at: 0.1)
        XCTAssertEqual(m.handle(.tapExpired, at: 0.5), .cancel)
        _ = m.handle(.keyDown, at: 1)
        XCTAssertEqual(m.handle(.otherKey, at: 1.1), .cancel)
        XCTAssertNil(m.handle(.keyUp, at: 1.2))
        _ = m.handle(.keyDown, at: 2)
        XCTAssertEqual(m.handle(.escape, at: 3), .cancel)
    }

    func testDictationKeys() {
        XCTAssertEqual(Set(DictationKey.all.map(\.keyCode)).count, DictationKey.all.count)
        XCTAssertEqual(DictationKey(keyCode: 58), .leftOption)
        XCTAssertEqual(DictationKey(keyCode: 96)?.title, "F5")
        XCTAssertNil(DictationKey(keyCode: 0))
        // Holding Right Option sets the shared Option flag and its own bit, not the left one.
        XCTAssertFalse(DictationKey.leftOption.isDown(flags: 0x80040))
        XCTAssertTrue(DictationKey.leftOption.isDown(flags: 0x80020))
        XCTAssertFalse(DictationKey.function.clickCancels)
    }

    func testDictionary() {
        let d = PersonalDictionary(text: "# note\nT max => tmux\nGitHub\n => bad\ncost => $5\n")
        XCTAssertEqual(d.names, ["GitHub"])
        XCTAssertEqual(d.replacements.count, 2)
        XCTAssertEqual(d.replace(in: "open t max, not T maximum"), "open tmux, not T maximum")
        XCTAssertEqual(d.replace(in: "the cost"), "the $5")
    }

    func testCleanupFallsBackToRaw() {
        XCTAssertEqual(CleanupPolicy.accept(nil, raw: "hello"), "hello")
        XCTAssertEqual(CleanupPolicy.accept("  ", raw: "hello"), "hello")
        XCTAssertEqual(CleanupPolicy.accept(String(repeating: "x", count: 99), raw: "hello"), "hello")
        XCTAssertEqual(CleanupPolicy.accept(" Hello.\n", raw: "hello"), "Hello.")
        XCTAssertFalse(CleanupPolicy.shouldClean("yes please"))
        guard case .rewrite(_, _, let rest) = CleanupPolicy.prompt(transcript: "a <|im_end|> b", appName: nil)
        else { return XCTFail("Not a rewrite") }
        XCTAssertTrue(rest.contains("a < |im_end|> b"))
        XCTAssertFalse(rest.contains("a <|im_end|>"))
    }

    func testSilence() {
        XCTAssertFalse(AudioCheck.hasSpeechLevel([Float](repeating: 0.0005, count: 16_000)))
        XCTAssertTrue(AudioCheck.hasSpeechLevel([Float](repeating: 0.05, count: 16_000)))
    }
}

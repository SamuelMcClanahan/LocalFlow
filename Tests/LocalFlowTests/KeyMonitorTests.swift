import AppKit
import FlowCore
import XCTest
@testable import LocalFlow

@MainActor
final class KeyMonitorTests: XCTestCase {
    /// Events are passed in directly, so these tests need no permission and ignore the real keyboard.
    private func leftOptionDown() throws -> NSEvent {
        try XCTUnwrap(
            NSEvent.keyEvent(
                with: .flagsChanged, location: .zero, modifierFlags: .init(rawValue: 0x8_0020), timestamp: 1,
                windowNumber: 0, context: nil, characters: "", charactersIgnoringModifiers: "", isARepeat: false,
                keyCode: 58))
    }

    func testCaptureReportsTheKeyPressed() throws {
        let monitor = KeyMonitor()
        var captured: [DictationKey?] = []
        monitor.captureKey { captured.append($0) }
        monitor.receive(try leftOptionDown())
        XCTAssertEqual(captured, [.leftOption])
    }

    func testCaptureTimesOut() {
        let monitor = KeyMonitor()
        var captured: [DictationKey?] = []
        monitor.captureKey(timeout: 0.05) { captured.append($0) }
        RunLoop.main.run(until: Date().addingTimeInterval(0.3))
        XCTAssertEqual(captured, [nil])
    }

    /// Losing Accessibility stops the monitor.
    func testStoppingCancelsCapture() throws {
        let monitor = KeyMonitor()
        var captured: [DictationKey?] = []
        var actions: [HotkeyMachine.Action] = []
        monitor.onAction = { actions.append($0) }
        monitor.captureKey(timeout: 0.05) { captured.append($0) }
        monitor.stop()
        monitor.receive(try leftOptionDown())
        RunLoop.main.run(until: Date().addingTimeInterval(0.3))
        XCTAssertEqual(captured, [], "the abandoned capture must neither take a key nor time out")
        XCTAssertEqual(actions, [.start], "the key must dictate again")
    }
}

import AppKit
import FlowCore
import XCTest
@testable import LocalFlow

@MainActor
final class KeyMonitorTests: XCTestCase {
    /// Events are passed in directly, so these tests need no permission and ignore the real keyboard.
    private func modifier(_ keyCode: UInt16, flags: UInt, at time: TimeInterval = 1) throws -> NSEvent {
        try XCTUnwrap(
            NSEvent.keyEvent(
                with: .flagsChanged, location: .zero, modifierFlags: .init(rawValue: flags), timestamp: time,
                windowNumber: 0, context: nil, characters: "", charactersIgnoringModifiers: "", isARepeat: false,
                keyCode: keyCode))
    }
    private func leftOptionDown() throws -> NSEvent { try modifier(58, flags: 0x8_0020) }

    /// Not saved. Right Command edits while a test runs.
    private func useEditingKey() { UserDefaults.standard.register(defaults: ["editingKeyCode": 54]) }
    override func tearDown() async throws { UserDefaults.standard.register(defaults: ["editingKeyCode": -1]) }

    private func watch(_ monitor: KeyMonitor) -> () -> [String] {
        var seen: [String] = []
        monitor.onAction = { seen.append("\($1) \($0)") }
        return { seen }
    }

    func testEditingKeyIsOffUntilChosen() throws {
        let monitor = KeyMonitor()
        let seen = watch(monitor)
        monitor.receive(try modifier(54, flags: 0x10_0010))
        XCTAssertEqual(seen(), [])
        useEditingKey()
        monitor.receive(try modifier(54, flags: 0x10_0010))
        monitor.receive(try modifier(54, flags: 0, at: 3))
        XCTAssertEqual(seen(), ["editing start", "editing finish"])
    }

    func testOnlyOneKeyWorksAtATime() throws {
        useEditingKey()
        let monitor = KeyMonitor()
        let seen = watch(monitor)
        monitor.receive(try leftOptionDown())
        monitor.receive(try modifier(54, flags: 0x18_0030, at: 2))
        monitor.receive(try modifier(58, flags: 0x10_0010, at: 3))
        monitor.receive(try modifier(54, flags: 0, at: 4))
        XCTAssertEqual(seen(), ["dictation start", "dictation finish"])
        monitor.receive(try modifier(54, flags: 0x10_0010, at: 5))
        XCTAssertEqual(seen().last, "editing start", "it works again afterwards")
    }

    func testOnlyTheUsersKeysCancel() throws {
        let monitor = KeyMonitor()
        let seen = watch(monitor)
        func paste(_ mark: Int64) throws -> NSEvent {
            let event = try XCTUnwrap(CGEvent(keyboardEventSource: nil, virtualKey: 9, keyDown: true))
            event.setIntegerValueField(.eventSourceUserData, value: mark)
            return try XCTUnwrap(NSEvent(cgEvent: event))
        }
        monitor.receive(try leftOptionDown())
        monitor.receive(try paste(0x4C46))
        XCTAssertEqual(seen(), ["dictation start"], "pasting an earlier dictation must not cancel this one")
        monitor.receive(try paste(0))
        XCTAssertEqual(seen(), ["dictation start", "dictation cancel"])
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
        monitor.onAction = { action, _ in actions.append(action) }
        monitor.captureKey(timeout: 0.05) { captured.append($0) }
        monitor.stop()
        monitor.receive(try leftOptionDown())
        RunLoop.main.run(until: Date().addingTimeInterval(0.3))
        XCTAssertEqual(captured, [], "the abandoned capture must neither take a key nor time out")
        XCTAssertEqual(actions, [.start], "the key must dictate again")
    }
}

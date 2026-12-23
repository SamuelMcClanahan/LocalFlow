import AppKit
import XCTest
@testable import LocalFlow

/// Each test has a clipboard of its own, so the real one is never touched.
@MainActor
final class ClipboardTests: XCTestCase {
    private let board = NSPasteboard(name: .init("local.localflow.tests.\(UUID().uuidString)"))
    private lazy var clipboard = Clipboard(board)

    override func setUp() async throws { put("mine") }
    override func tearDown() async throws { board.releaseGlobally() }

    private func put(_ text: String) {
        board.clearContents()
        board.setString(text, forType: .string)
    }
    private var text: String? { board.string(forType: .string) }

    func testLendsAndRestores() async throws {
        var pasted: String?
        clipboard.lend("dictated", for: 0.05) { pasted = text }
        XCTAssertEqual(pasted, "dictated")
        try await Task.sleep(for: .milliseconds(200))
        XCTAssertEqual(text, "mine")
    }

    func testKeepsWhatTheUserCopiesMeanwhile() async throws {
        clipboard.lend("dictated", for: 0.05) {}
        put("copied just now")
        try await Task.sleep(for: .milliseconds(200))
        XCTAssertEqual(text, "copied just now")
    }

    func testCatchesACopyAndRestores() async {
        let caught = await clipboard.catchText { put("selected") }
        XCTAssertEqual(caught, "selected")
        XCTAssertEqual(text, "mine")
    }

    func testNothingSelected() async {
        let count = board.changeCount
        let caught = await clipboard.catchText(within: 0.05) {}
        XCTAssertNil(caught, "what the user copied earlier is not a selection")
        XCTAssertEqual(text, "mine")
        XCTAssertEqual(board.changeCount, count, "an untouched clipboard stays untouched")
    }

    func testCopyRightAfterAPasteStillRestoresTheUsersClipboard() async throws {
        clipboard.lend("dictated", for: 0.1) {}
        let caught = await clipboard.catchText { put("selected") }
        XCTAssertEqual(caught, "selected")
        XCTAssertEqual(text, "mine")
        clipboard.lend("dictated", for: 0.1) {}
        let nothing = await clipboard.catchText(within: 0.03) {}
        XCTAssertNil(nothing, "our own text is not a selection")
        try await Task.sleep(for: .milliseconds(200))
        XCTAssertEqual(text, "mine")
    }
}

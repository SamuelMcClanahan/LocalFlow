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

    func testAWholeLineFromACodeEditorIsNotASelection() async {
        for (isEmpty, expected) in [(true, nil), (false, "let a = 1")] {
            let caught = await clipboard.catchText {
                put("let a = 1")
                let data = "\u{1}vscode-editor-data{\"version\":1,\"isFromEmptySelection\":\(isEmpty),\"mode\":\"swift\"}"
                board.setData(data.data(using: .utf16LittleEndian)!, forType: .init("org.chromium.web-custom-data"))
            }
            XCTAssertEqual(caught, expected)
            XCTAssertEqual(text, "mine")
        }
    }

    func testEscapeDoesNotLeaveTheCopyBehind() async {
        let copying = Task {
            await clipboard.catchText {
                DispatchQueue.main.asyncAfter(deadline: .now() + 0.1) { self.put("selected") }
            }
        }
        copying.cancel()
        _ = await copying.value
        XCTAssertEqual(text, "mine")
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

/// Before pasting over a selection, LocalFlow checks that it is still the same one.
@MainActor
final class SelectionTests: XCTestCase {
    private func isStillThere(
        isReadable: Bool, front: [pid_t] = [7], readable: String? = nil, copied: String? = nil
    ) async -> Bool {
        var front = front
        return await Selection(text: "old", app: 7, isReadable: isReadable).isStillThere(
            in: { front.count > 1 ? front.removeFirst() : front.first },
            readable: { readable }, copied: { copied })
    }

    func testAppsThatReportTheirSelection() async {
        let same = await isStillThere(isReadable: true, readable: "old")
        XCTAssertTrue(same)
        let other = await isStillThere(isReadable: true, readable: "other", copied: "old")
        XCTAssertFalse(other)
        let none = await isStillThere(isReadable: true)
        XCTAssertFalse(none)
    }

    func testAppsThatOnlyCopy() async {
        let same = await isStillThere(isReadable: false, copied: "old")
        XCTAssertTrue(same)
        let other = await isStillThere(isReadable: false, copied: "other")
        XCTAssertFalse(other, "something else is selected now")
        let none = await isStillThere(isReadable: false)
        XCTAssertFalse(none, "the cursor moved and nothing is selected")
    }

    func testAnotherAppInFront() async {
        let before = await isStillThere(isReadable: false, front: [8], copied: "old")
        XCTAssertFalse(before)
        let during = await isStillThere(isReadable: false, front: [7, 8], copied: "old")
        XCTAssertFalse(during, "the user switched while the selection was being copied")
    }
}

import AppKit
import Carbon.HIToolbox

/// Borrows the clipboard for a moment, then puts back what was on it.
@MainActor
final class Clipboard {
    static let general = Clipboard(.general)

    private let board: NSPasteboard
    /// What the user had copied, while something of ours is on the clipboard.
    private var saved: [[(NSPasteboard.PasteboardType, Data)]]?
    /// The change count after our text went on. Any other count means something else was copied since.
    private var ours = 0
    private var restoring: DispatchWorkItem?

    init(_ board: NSPasteboard) { self.board = board }

    /// Puts text on the clipboard, lets `use` paste it, and restores the clipboard afterwards.
    func lend(_ text: String, for seconds: TimeInterval = 0.6, _ use: () -> Void) {
        borrow()
        let item = NSPasteboardItem()
        item.setString(text, forType: .string)
        // Asks clipboard managers not to record the text.
        item.setData(Data(), forType: .init("org.nspasteboard.TransientType"))
        board.clearContents()
        board.writeObjects([item])
        ours = board.changeCount
        use()
        let work = DispatchWorkItem { [weak self] in self?.restore() }
        restoring = work
        DispatchQueue.main.asyncAfter(deadline: .now() + seconds, execute: work)
    }

    /// The text that `copy` makes another app put on the clipboard, or nil if none arrives in time.
    func catchText(within seconds: TimeInterval = 0.4, _ copy: () -> Void) async -> String? {
        let wasLent = borrow()
        let before = board.changeCount
        let deadline = Date().addingTimeInterval(seconds)
        copy()
        var text: String?
        while text == nil, Date() < deadline {
            // A task of its own, so that Escape doesn't cut the wait short and leave the copy behind.
            await Task { try? await Task.sleep(for: .milliseconds(15)) }.value
            if board.changeCount != before { text = board.string(forType: .string) }
        }
        if isLineWithoutSelection { text = nil }
        if board.changeCount == before, !wasLent {
            // Nothing arrived, so the clipboard still has what the user copied.
            saved = nil
        } else {
            ours = board.changeCount
            restore()
        }
        return text.flatMap { $0.isEmpty ? nil : $0 }
    }

    /// With nothing selected, VS Code and the editors built on it copy the whole line. They say so in the
    /// data that Chromium keeps for web pages, which is UTF-16.
    private var isLineWithoutSelection: Bool {
        guard let mark = "\"isFromEmptySelection\":true".data(using: .utf16LittleEndian) else { return false }
        return board.data(forType: .init("org.chromium.web-custom-data"))?.range(of: mark) != nil
    }

    /// Returns true if text of ours is still there. It must not be taken for something the user copied.
    @discardableResult
    private func borrow() -> Bool {
        restoring?.cancel()
        if saved != nil, board.changeCount == ours { return true }
        saved = (board.pasteboardItems ?? []).map { item in
            item.types.compactMap { type in item.data(forType: type).map { (type, $0) } }
        }
        return false
    }

    private func restore() {
        defer { saved = nil }
        // Leave the clipboard alone if something else was copied meanwhile.
        guard let saved, board.changeCount == ours else { return }
        board.clearContents()
        board.writeObjects(saved.map { contents in
            let item = NSPasteboardItem()
            for (type, data) in contents { item.setData(data, forType: type) }
            return item
        })
    }
}

/// Presses ⌘C and ⌘V for the user.
enum Shortcut {
    case copy, paste

    /// Marks our own key presses, which must not count as the user typing.
    private static let mark: Int64 = 0x4C46

    static func isOurs(_ event: NSEvent) -> Bool {
        event.cgEvent?.getIntegerValueField(.eventSourceUserData) == mark
    }

    func press() {
        let source = CGEventSource(stateID: .privateState)
        source?.userData = Self.mark
        for down in [true, false] {
            let key = CGKeyCode(self == .copy ? kVK_ANSI_C : kVK_ANSI_V)
            let event = CGEvent(keyboardEventSource: source, virtualKey: key, keyDown: down)
            event?.flags = .maskCommand
            event?.post(tap: .cghidEventTap)
        }
    }
}

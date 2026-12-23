import AppKit
import Carbon.HIToolbox

/// Puts text into the frontmost app by pasting, then restores the clipboard.
@MainActor
enum Inserter {
    enum Outcome { case pasted, copiedOnly }

    /// Pastes at the cursor.
    static func insert(_ text: String) -> Outcome { paste(needsLeadingSpace ? " " + text : text) }

    /// Pastes over the selection, unless it is gone. Then the text would land in the wrong place.
    static func replace(_ selection: Selection, with text: String) async throws -> Outcome {
        let isStillThere = await selection.isStillThere()
        // Escape also counts while the selection is being checked.
        try Task.checkCancellation()
        return isStillThere ? paste(text) : copy(text)
    }

    private static func paste(_ text: String) -> Outcome {
        guard AXIsProcessTrusted(), !IsSecureEventInputEnabled() else { return copy(text) }
        Clipboard.general.lend(text) { Shortcut.paste.press() }
        return .pasted
    }

    private static func copy(_ text: String) -> Outcome {
        NSPasteboard.general.clearContents()
        NSPasteboard.general.setString(text, forType: .string)
        return .copiedOnly
    }

    /// True when the cursor sits directly after a sentence or word, so dictations don't run together.
    private static var needsLeadingSpace: Bool {
        guard let character = FocusedText()?.characterBeforeCursor else { return false }
        return character.isLetter || character.isNumber || ".,!?;:)".contains(character)
    }
}

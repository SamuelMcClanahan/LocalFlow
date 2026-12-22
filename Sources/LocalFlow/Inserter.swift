import AppKit
import Carbon.HIToolbox

/// Puts text at the cursor of the frontmost app by pasting, then restores the clipboard.
@MainActor
enum Inserter {
    enum Outcome { case pasted, copiedOnly }

    static func insert(_ text: String) -> Outcome {
        let board = NSPasteboard.general
        guard AXIsProcessTrusted(), !IsSecureEventInputEnabled() else {
            board.clearContents()
            board.setString(text, forType: .string)
            return .copiedOnly
        }
        let saved = (board.pasteboardItems ?? []).map { item in
            item.types.compactMap { type in item.data(forType: type).map { (type, $0) } }
        }
        let item = NSPasteboardItem()
        item.setString(needsLeadingSpace() ? " " + text : text, forType: .string)
        // Asks clipboard managers not to record the dictation.
        item.setData(Data(), forType: .init("org.nspasteboard.TransientType"))
        board.clearContents()
        board.writeObjects([item])
        let ours = board.changeCount
        pressPaste()

        DispatchQueue.main.asyncAfter(deadline: .now() + 0.6) {
            // Leave the clipboard alone if something else was copied meanwhile.
            guard board.changeCount == ours else { return }
            board.clearContents()
            board.writeObjects(saved.map { contents in
                let item = NSPasteboardItem()
                for (type, data) in contents { item.setData(data, forType: type) }
                return item
            })
        }
        return .pasted
    }

    private static func pressPaste() {
        let source = CGEventSource(stateID: .privateState)
        for down in [true, false] {
            let event = CGEvent(keyboardEventSource: source, virtualKey: CGKeyCode(kVK_ANSI_V), keyDown: down)
            event?.flags = .maskCommand
            event?.post(tap: .cghidEventTap)
        }
    }

    /// True when the cursor sits directly after a sentence or word, so dictations don't run together.
    private static func needsLeadingSpace() -> Bool {
        let system = AXUIElementCreateSystemWide()
        AXUIElementSetMessagingTimeout(system, 0.2)
        var focused: CFTypeRef?
        guard AXUIElementCopyAttributeValue(system, kAXFocusedUIElementAttribute as CFString, &focused) == .success,
            let focused, CFGetTypeID(focused) == AXUIElementGetTypeID()
        else { return false }
        let element = focused as! AXUIElement
        AXUIElementSetMessagingTimeout(element, 0.2)
        var selection: CFTypeRef?
        guard AXUIElementCopyAttributeValue(element, kAXSelectedTextRangeAttribute as CFString, &selection) == .success,
            let selection, CFGetTypeID(selection) == AXValueGetTypeID()
        else { return false }
        var range = CFRange()
        guard AXValueGetValue(selection as! AXValue, .cfRange, &range), range.location > 0 else { return false }
        var previous = CFRange(location: range.location - 1, length: 1)
        var text: CFTypeRef?
        guard let parameter = AXValueCreate(.cfRange, &previous),
            AXUIElementCopyParameterizedAttributeValue(
                element, kAXStringForRangeParameterizedAttribute as CFString, parameter, &text) == .success,
            let character = (text as? String)?.last
        else { return false }
        return character.isLetter || character.isNumber || ".,!?;:)".contains(character)
    }
}

import AppKit
import Carbon.HIToolbox

/// The text selected in the frontmost app.
struct Selection {
    let text: String
    var app: pid_t?
    /// False when only copying could tell what is selected.
    var isReadable = false

    @MainActor
    static func read() async -> Selection? {
        guard AXIsProcessTrusted(), !IsSecureEventInputEnabled() else { return nil }
        let app = NSWorkspace.shared.frontmostApplication?.processIdentifier
        if let text = FocusedText()?.selected { return Selection(text: text, app: app, isReadable: true) }
        guard let text = await copied() else { return nil }
        return Selection(text: text, app: app)
    }

    /// Many browsers and editors don't report their selection, but all of them can copy it.
    @MainActor
    private static func copied() async -> String? {
        await Clipboard.general.catchText { Shortcut.copy.press() }
    }

    /// False when pasting would no longer replace this text.
    @MainActor
    func isStillThere() async -> Bool {
        await isStillThere(
            in: { NSWorkspace.shared.frontmostApplication?.processIdentifier },
            readable: { FocusedText()?.selected }, copied: Self.copied)
    }

    /// Asks the same way the text was first read, because an app can answer the two differently.
    @MainActor
    func isStillThere(
        in front: () -> pid_t?, readable: () -> String?, copied: () async -> String?
    ) async -> Bool {
        guard front() == app else { return false }
        if isReadable { return readable() == text }
        // Copying takes a moment, in which the user can switch to another app.
        return await copied() == text && front() == app
    }
}

/// The text field with the cursor, as far as its app describes it.
struct FocusedText {
    private let element: AXUIElement

    init?() {
        let system = AXUIElementCreateSystemWide()
        AXUIElementSetMessagingTimeout(system, 0.2)
        var focused: CFTypeRef?
        guard AXUIElementCopyAttributeValue(system, kAXFocusedUIElementAttribute as CFString, &focused) == .success,
            let focused, CFGetTypeID(focused) == AXUIElementGetTypeID()
        else { return nil }
        element = focused as! AXUIElement
        AXUIElementSetMessagingTimeout(element, 0.2)
    }

    /// Nil when nothing is selected or the app doesn't say.
    var selected: String? {
        var text: CFTypeRef?
        guard AXUIElementCopyAttributeValue(element, kAXSelectedTextAttribute as CFString, &text) == .success,
            let text = text as? String, !text.isEmpty
        else { return nil }
        return text
    }

    var characterBeforeCursor: Character? {
        var selection: CFTypeRef?
        guard AXUIElementCopyAttributeValue(element, kAXSelectedTextRangeAttribute as CFString, &selection) == .success,
            let selection, CFGetTypeID(selection) == AXValueGetTypeID()
        else { return nil }
        var range = CFRange()
        guard AXValueGetValue(selection as! AXValue, .cfRange, &range), range.location > 0 else { return nil }
        var previous = CFRange(location: range.location - 1, length: 1)
        var text: CFTypeRef?
        guard let parameter = AXValueCreate(.cfRange, &previous),
            AXUIElementCopyParameterizedAttributeValue(
                element, kAXStringForRangeParameterizedAttribute as CFString, parameter, &text) == .success
        else { return nil }
        return (text as? String)?.last
    }
}

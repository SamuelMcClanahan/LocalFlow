import AppKit
import FlowCore

/// Watches the dictation key and the editing key in every app. Needs Accessibility permission.
@MainActor
final class KeyMonitor {
    var onAction: ((HotkeyMachine.Action, Purpose) -> Void)?
    var onEscape: (() -> Void)?

    private var machine = HotkeyMachine()
    private var monitor: Any?
    /// Which key the machine is following. The other key does nothing until this one is done.
    private var active = Purpose.dictation
    private var down: Set<UInt16> = []
    private var tapTimer: Timer?
    private var onCapture: ((DictationKey?) -> Void)?
    private var captureTimer: Timer?

    func start() {
        stop()
        monitor = NSEvent.addGlobalMonitorForEvents(
            matching: [.flagsChanged, .keyDown, .keyUp, .leftMouseDown, .rightMouseDown]
        ) { [weak self] event in
            MainActor.assumeIsolated { self?.receive(event) }
        }
    }

    func stop() {
        if let monitor { NSEvent.removeMonitor(monitor) }
        monitor = nil
        captureTimer?.invalidate()
        onCapture = nil
        reset()
    }

    func reset() {
        tapTimer?.invalidate()
        machine.reset()
        down = []
    }

    /// Reports the next usable key pressed, or nil after Escape or the timeout.
    func captureKey(timeout: TimeInterval = 10, _ done: @escaping (DictationKey?) -> Void) {
        reset()
        onCapture = done
        captureTimer?.invalidate()
        captureTimer = Timer.scheduledTimer(withTimeInterval: timeout, repeats: false) { [weak self] _ in
            MainActor.assumeIsolated { self?.finishCapture(nil) }
        }
    }

    private func finishCapture(_ key: DictationKey?) {
        captureTimer?.invalidate()
        let done = onCapture
        onCapture = nil
        // The key is still held, so its release must not count as a press.
        down = key.map { [$0.keyCode] } ?? []
        done?(key)
    }

    private func capture(_ event: NSEvent) {
        let isKey = event.type == .keyDown || event.type == .flagsChanged
        guard isKey else { return }
        if event.type == .keyDown, event.keyCode == 53 { return finishCapture(nil) }
        guard let key = DictationKey(keyCode: event.keyCode) else { return }
        if key.isModifier {
            guard event.type == .flagsChanged, key.isDown(flags: event.modifierFlags.rawValue) else { return }
        }
        finishCapture(key)
    }

    func receive(_ event: NSEvent) {
        switch event.type {
        case .leftMouseDown, .rightMouseDown:
            if onCapture == nil, Settings.key(for: active)?.clickCancels == true { send(.otherKey, event.timestamp) }
            return
        case .keyDown, .keyUp:
            // The ⌘C or ⌘V of an earlier job must not cancel what is being said now.
            if Shortcut.isOurs(event) { return }
        default: break
        }
        if onCapture != nil { return capture(event) }
        let purpose: Purpose? =
            switch event.keyCode {
            case Settings.key.keyCode: .dictation
            case Settings.editingKey?.keyCode: .editing
            default: nil
            }
        let key = purpose.flatMap(Settings.key(for:))
        switch event.type {
        case .flagsChanged:
            guard let purpose, let key, key.isModifier else { return }
            change(purpose, key, to: key.isDown(flags: event.modifierFlags.rawValue), event.timestamp)
        case .keyDown where event.keyCode == 53:
            // Escape ends the recording first; only then does it reach earlier dictations.
            if !send(.escape, event.timestamp) { onEscape?() }
        case .keyDown, .keyUp:
            if let purpose, let key, !key.isModifier {
                change(purpose, key, to: event.type == .keyDown, event.timestamp)
            } else if event.type == .keyDown {
                send(.otherKey, event.timestamp)
            }
        default:
            break
        }
    }

    private func change(_ purpose: Purpose, _ key: DictationKey, to isDown: Bool, _ time: TimeInterval) {
        guard isDown != down.contains(key.keyCode) else { return }
        if isDown { down.insert(key.keyCode) } else { down.remove(key.keyCode) }
        if isDown, machine.isIdle { active = purpose }
        if purpose == active { send(isDown ? .keyDown : .keyUp, time) }
    }

    @discardableResult
    private func send(_ event: HotkeyMachine.Event, _ time: TimeInterval) -> Bool {
        guard let action = machine.handle(event, at: time) else { return false }
        tapTimer?.invalidate()
        if action == .waitForSecondTap {
            tapTimer = Timer.scheduledTimer(withTimeInterval: HotkeyMachine.secondTapWindow, repeats: false) { [weak self] _ in
                MainActor.assumeIsolated { _ = self?.send(.tapExpired, 0) }
            }
        }
        onAction?(action, active)
        return true
    }
}

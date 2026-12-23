import AppKit

/// Small pill near the bottom of the screen. Never takes focus or clicks.
@MainActor
final class HUD {
    enum State: Equatable { case hidden, listening(Purpose, handsFree: Bool), working(Purpose), message(String) }

    private let panel: NSPanel
    private let view = PillView()
    private var timer: Timer?

    init() {
        panel = NSPanel(
            contentRect: .zero, styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: true)
        panel.level = .statusBar
        panel.isOpaque = false
        panel.backgroundColor = .clear
        panel.hasShadow = true
        panel.ignoresMouseEvents = true
        panel.hidesOnDeactivate = false
        panel.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .stationary]
        panel.contentView = view
    }

    func show(_ state: State, seconds: TimeInterval = 2.5) {
        timer?.invalidate()
        view.state = state
        guard state != .hidden else { return panel.orderOut(nil) }
        layout()
        panel.orderFrontRegardless()
        switch state {
        case .message:
            timer = after(seconds) { $0.panel.orderOut(nil) }
        case .listening:
            // Bluetooth microphones can take seconds to start; words said before then are lost.
            timer = after(0.4) {
                $0.view.isWaiting = !$0.view.hasAudio
                $0.layout()
            }
        default: break
        }
    }

    private func after(_ seconds: TimeInterval, _ act: @escaping @MainActor (HUD) -> Void) -> Timer {
        Timer.scheduledTimer(withTimeInterval: seconds, repeats: false) { [weak self] _ in
            MainActor.assumeIsolated { if let self { act(self) } }
        }
    }

    private func layout() {
        let size = view.fittingPill
        let mouse = NSEvent.mouseLocation
        let screen = NSScreen.screens.first { $0.frame.contains(mouse) } ?? NSScreen.main
        if let area = screen?.visibleFrame {
            panel.setFrame(
                NSRect(x: area.midX - size.width / 2, y: area.minY + 24, width: size.width, height: size.height),
                display: true)
        }
    }

    func level(_ value: Float) {
        let wasWaiting = view.isWaiting
        view.push(CGFloat(value))
        if wasWaiting { layout() }
    }
}

private final class PillView: NSView {
    private static let bars = 16
    private var levels = [CGFloat](repeating: 0, count: bars)
    private let font = NSFont.systemFont(ofSize: 12, weight: .medium)

    var state = HUD.State.hidden {
        didSet {
            if case .listening = state, case .listening = oldValue {} else {
                levels = [CGFloat](repeating: 0, count: Self.bars)
                hasAudio = false
                isWaiting = false
            }
            needsDisplay = true
        }
    }
    private(set) var hasAudio = false
    var isWaiting = false { didSet { needsDisplay = true } }

    private var label: String {
        if isWaiting { return "Starting microphone…" }
        return switch state {
        case .hidden, .listening(.dictation, false): ""
        case .listening(.editing, false): "Say the change"
        case .listening(_, true): "Tap to finish"
        case .working(.dictation): "Transcribing…"
        case .working(.editing): "Editing…"
        case .message(let text): text
        }
    }

    private var isListening: Bool { if case .listening = state { true } else { false } }
    private var showsBars: Bool { isListening && !isWaiting }
    private var barsWidth: CGFloat { showsBars ? CGFloat(Self.bars) * 5 : 0 }
    private var labelWidth: CGFloat { label.isEmpty ? 0 : ceil((label as NSString).size(withAttributes: [.font: font]).width) }

    var fittingPill: NSSize {
        NSSize(width: 28 + barsWidth + labelWidth + (showsBars && !label.isEmpty ? 10 : 0), height: 32)
    }

    func push(_ level: CGFloat) {
        guard isListening else { return }
        hasAudio = true
        isWaiting = false
        levels.removeFirst()
        levels.append(level)
        needsDisplay = true
    }

    override func draw(_ dirtyRect: NSRect) {
        NSColor.black.withAlphaComponent(0.85).setFill()
        NSBezierPath(roundedRect: bounds, xRadius: bounds.height / 2, yRadius: bounds.height / 2).fill()
        var x: CGFloat = 14
        if showsBars {
            NSColor.white.setFill()
            for level in levels {
                let height = 3 + level * 17
                NSBezierPath(
                    roundedRect: NSRect(x: x, y: bounds.midY - height / 2, width: 3, height: height),
                    xRadius: 1.5, yRadius: 1.5
                ).fill()
                x += 5
            }
            x += 10
        }
        let text = NSAttributedString(string: label, attributes: [.font: font, .foregroundColor: NSColor.white])
        text.draw(at: NSPoint(x: x, y: bounds.midY - text.size().height / 2))
    }
}

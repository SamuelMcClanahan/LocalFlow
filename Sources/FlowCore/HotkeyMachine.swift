import Foundation

/// Decides what the dictation key means. Hold to talk; tap twice to talk hands-free, then
/// tap once to finish; Escape, or using the key in a shortcut, cancels.
public struct HotkeyMachine {
    public enum Event { case keyDown, keyUp, otherKey, escape, tapExpired }
    public enum Action: Equatable { case start, finish, cancel, waitForSecondTap, lock }
    private enum State { case idle, held(since: TimeInterval), awaitingSecondTap, locked }

    public static let tapLength: TimeInterval = 0.25
    public static let secondTapWindow: TimeInterval = 0.35
    private var state = State.idle

    public init() {}

    public mutating func handle(_ event: Event, at time: TimeInterval) -> Action? {
        switch (state, event) {
        case (.idle, .keyDown):
            state = .held(since: time)
            return .start
        case (.held(let since), .keyUp):
            if time - since < Self.tapLength {
                state = .awaitingSecondTap
                return .waitForSecondTap
            }
            state = .idle
            return .finish
        case (.awaitingSecondTap, .keyDown):
            state = .locked
            return .lock
        case (.awaitingSecondTap, .tapExpired), (.awaitingSecondTap, .otherKey),
            (.held, .otherKey), (.held, .escape), (.awaitingSecondTap, .escape), (.locked, .escape):
            state = .idle
            return .cancel
        case (.locked, .keyDown):
            state = .idle
            return .finish
        default:
            return nil
        }
    }

    public mutating func reset() { state = .idle }

    public var isIdle: Bool { if case .idle = state { true } else { false } }
}

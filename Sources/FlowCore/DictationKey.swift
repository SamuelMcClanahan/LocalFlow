import Foundation

/// A key that can start dictation: any modifier, or a function key.
public struct DictationKey: Equatable, Sendable {
    public let keyCode: UInt16
    public let title: String
    /// The event flag set while this exact modifier is held. Nil for function keys.
    let flag: UInt?

    public static let leftOption = DictationKey(keyCode: 58, title: "Left Option", flag: 0x20)
    public static let function = DictationKey(keyCode: 63, title: "Fn (Globe)", flag: 0x80_0000)
    public static let leftControl = DictationKey(keyCode: 59, title: "Left Control", flag: 0x1)
    public static let rightCommand = DictationKey(keyCode: 54, title: "Right Command", flag: 0x10)

    /// Offered in the menu. Anything in `all` can be chosen by pressing it.
    public static let common = [leftOption, function, leftControl, rightCommand]

    public static let all: [DictationKey] =
        common + [
            DictationKey(keyCode: 61, title: "Right Option", flag: 0x40),
            DictationKey(keyCode: 62, title: "Right Control", flag: 0x2000),
            DictationKey(keyCode: 55, title: "Left Command", flag: 0x8),
            DictationKey(keyCode: 56, title: "Left Shift", flag: 0x2),
            DictationKey(keyCode: 60, title: "Right Shift", flag: 0x4),
        ]
        + [122, 120, 99, 118, 96, 97, 98, 100, 101, 109, 103, 111, 105, 107, 113, 106, 64, 79, 80, 90]
        .enumerated().map { DictationKey(keyCode: $1, title: "F\($0 + 1)", flag: nil) }

    public init?(keyCode: UInt16) {
        guard let key = Self.all.first(where: { $0.keyCode == keyCode }) else { return nil }
        self = key
    }

    private init(keyCode: UInt16, title: String, flag: UInt?) {
        self.keyCode = keyCode
        self.title = title
        self.flag = flag
    }

    public var isModifier: Bool { flag != nil }

    /// Clicking with Option, Command, Control or Shift held is a shortcut, not dictation.
    public var clickCancels: Bool { isModifier && self != .function }

    public func isDown(flags: UInt) -> Bool {
        flag.map { flags & $0 != 0 } ?? false
    }
}

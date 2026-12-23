import FlowCore
import Foundation

/// What the words spoken while holding a key are for.
enum Purpose { case dictation, editing }

enum Settings {
    private static let defaults = UserDefaults.standard

    static var key: DictationKey {
        get {
            (defaults.object(forKey: "keyCode") as? Int)
                .flatMap { UInt16(exactly: $0) }.flatMap(DictationKey.init) ?? .leftOption
        }
        set { defaults.set(Int(newValue.keyCode), forKey: "keyCode") }
    }

    /// The key for Command Mode, or nil while that is off.
    static var editingKey: DictationKey? {
        get { (defaults.object(forKey: "editingKeyCode") as? Int).flatMap { UInt16(exactly: $0) }.flatMap(DictationKey.init) }
        set { defaults.set(newValue.map { Int($0.keyCode) }, forKey: "editingKeyCode") }
    }

    static func key(for purpose: Purpose) -> DictationKey? { purpose == .dictation ? key : editingKey }

    /// The chosen microphone's ID, or nil to pick one automatically.
    static var microphone: String? {
        get { defaults.string(forKey: Microphone.settingKey) }
        set { defaults.set(newValue, forKey: Microphone.settingKey) }
    }

    static var cleanup: Bool {
        get { defaults.object(forKey: "cleanup") as? Bool ?? true }
        set { defaults.set(newValue, forKey: "cleanup") }
    }

    static var style: WritingStyle {
        get { defaults.string(forKey: "style").flatMap(WritingStyle.init) ?? .formal }
        set { defaults.set(newValue.rawValue, forKey: "style") }
    }

    /// Apps with a style of their own, by bundle ID.
    private static var appStyles: [String: String] {
        get { defaults.dictionary(forKey: "appStyles") as? [String: String] ?? [:] }
        set { defaults.set(newValue, forKey: "appStyles") }
    }

    static func ownStyle(of app: String) -> WritingStyle? { appStyles[app].flatMap(WritingStyle.init) }
    static func setOwnStyle(_ style: WritingStyle?, of app: String) { appStyles[app] = style?.rawValue }
    static func style(in app: String?) -> WritingStyle { app.flatMap(ownStyle) ?? style }
}

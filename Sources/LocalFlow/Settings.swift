import FlowCore
import Foundation

enum Settings {
    private static let defaults = UserDefaults.standard

    static var key: DictationKey {
        get {
            (defaults.object(forKey: "keyCode") as? Int)
                .flatMap { UInt16(exactly: $0) }.flatMap(DictationKey.init) ?? .leftOption
        }
        set { defaults.set(Int(newValue.keyCode), forKey: "keyCode") }
    }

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

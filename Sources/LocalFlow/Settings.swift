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
}

import AVFoundation
import CoreAudio
import IOKit

public struct Microphone: Equatable, Sendable {
    public let id: String
    public let name: String
    public let isBuiltIn: Bool

    public init(id: String, name: String, isBuiltIn: Bool = false) {
        self.id = id
        self.name = name
        self.isBuiltIn = isBuiltIn
    }

    public static let settingKey = "microphone"

    /// The microphone ID chosen in the LocalFlow app, for other programs. Nil means automatic.
    public static func chosenInApp(domain: String = "local.localflow.mac") -> String? {
        UserDefaults(suiteName: domain)?.string(forKey: settingKey)
    }

    public static func connected() -> [Microphone] {
        AVCaptureDevice.DiscoverySession(
            deviceTypes: [.microphone, .external], mediaType: .audio, position: .unspecified
        ).devices.map {
            Microphone(
                id: $0.uniqueID, name: $0.localizedName,
                isBuiltIn: UInt32(bitPattern: $0.transportType) == kAudioDeviceTransportTypeBuiltIn)
        }
    }

    /// The microphone to record with. `chosen` is the ID picked in the menu, or nil for automatic.
    public static func toUse(chosen: String?) -> Microphone? {
        pick(
            chosen: chosen, from: connected(), systemDefault: AVCaptureDevice.default(for: .audio)?.uniqueID,
            lidClosed: isLidClosed)
    }

    /// Automatic prefers the Mac's own microphone: AirPods take seconds to switch to microphone
    /// mode, sound worse, and can send silence. A closed lid turns the Mac's microphone off.
    static func pick(chosen: String?, from all: [Microphone], systemDefault: String?, lidClosed: Bool) -> Microphone? {
        if let match = all.first(where: { $0.id == chosen }) { return match }
        let usable = lidClosed ? all.filter { !$0.isBuiltIn } : all
        return usable.first { $0.isBuiltIn } ?? usable.first { $0.id == systemDefault } ?? usable.first
    }

    private static var isLidClosed: Bool {
        let power = IOServiceGetMatchingService(kIOMainPortDefault, IOServiceMatching("IOPMrootDomain"))
        guard power != 0 else { return false }
        defer { IOObjectRelease(power) }
        let state = IORegistryEntryCreateCFProperty(power, "AppleClamshellState" as CFString, nil, 0)
        return state?.takeRetainedValue() as? Bool ?? false
    }
}

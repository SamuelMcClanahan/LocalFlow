import Foundation

public enum Paths {
    /// `LOCALFLOW_SUPPORT` points a test run at another folder, to see what a new user sees.
    public static let support = ProcessInfo.processInfo.environment["LOCALFLOW_SUPPORT"]
        .map { URL(fileURLWithPath: $0, isDirectory: true) }
        ?? FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
        .appendingPathComponent("LocalFlow", isDirectory: true)
    public static let speechModel = support.appendingPathComponent("Models/fluid-speech-pro", isDirectory: true)
    public static let cleanupModel = support.appendingPathComponent("Models/cleanup", isDirectory: true)
    public static let editingModel = support.appendingPathComponent("Models/editing", isDirectory: true)
    public static let dictionary = support.appendingPathComponent("dictionary.txt")
}

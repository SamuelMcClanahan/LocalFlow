import Foundation

public enum Paths {
    public static let support = FileManager.default
        .urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
        .appendingPathComponent("LocalFlow", isDirectory: true)
    public static let speechModel = support.appendingPathComponent("Models/fluid-parakeet-pro-coreml", isDirectory: true)
    public static let cleanupModel = support.appendingPathComponent("Models/cleanup", isDirectory: true)
    public static let dictionary = support.appendingPathComponent("dictionary.txt")
}

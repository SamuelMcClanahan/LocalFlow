import CryptoKit
import XCTest
@testable import FlowCore

final class ModelDownloaderTests: XCTestCase {
    private var root: URL!
    private var server: URL { root.appendingPathComponent("server", isDirectory: true) }
    private var folder: URL { root.appendingPathComponent("Models/speech", isDirectory: true) }

    override func setUpWithError() throws {
        root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try write("small", to: server.appendingPathComponent("config.json"))
        try write(String(repeating: "weights", count: 100_000), to: server.appendingPathComponent("Encoder/weight.bin"))
    }

    override func tearDown() { try? FileManager.default.removeItem(at: root) }

    private func write(_ text: String, to url: URL) throws {
        try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
        try Data(text.utf8).write(to: url)
    }

    /// The package as published: what the server holds now.
    private func package() throws -> ModelPackage {
        let files = try ["config.json", "Encoder/weight.bin"].map { path in
            let data = try Data(contentsOf: server.appendingPathComponent(path))
            let hash = SHA256.hash(data: data).map { String(format: "%02x", $0) }.joined()
            return ModelPackage.File(path, Int64(data.count), hash)
        }
        return ModelPackage(source: server, folder: folder, files: files)
    }

    private func download(_ package: ModelPackage) async throws {
        try await ModelDownloader([package], retryDelay: .zero).run { XCTAssertLessThanOrEqual($0, 1) }
    }

    func testInstallsEveryFileOnce() async throws {
        let package = try package()
        XCTAssertFalse(package.isInstalled)
        try await download(package)
        XCTAssertTrue(package.isInstalled)
        XCTAssertFalse(FileManager.default.fileExists(atPath: folder.path + ".download"))
        XCTAssertEqual(ModelDownloader([package]).size, 0, "nothing is left to download")
    }

    func testDamagedFileIsNeverInstalled() async throws {
        let package = try package()
        // Same size, other content.
        try write("smell", to: server.appendingPathComponent("config.json"))
        do {
            try await download(package)
            XCTFail("a damaged file must stop the download")
        } catch ModelDownloader.Failure.damaged(let file) {
            XCTAssertEqual(file, "config.json")
        }
        XCTAssertFalse(package.isInstalled)
    }

    func testStoppedDownloadKeepsFinishedFiles() async throws {
        let package = try package()
        let weights = server.appendingPathComponent("Encoder/weight.bin")
        let content = try Data(contentsOf: weights)
        try FileManager.default.removeItem(at: weights)
        do {
            try await download(package)
            XCTFail("a missing file must stop the download")
        } catch {}
        XCTAssertFalse(package.isInstalled)
        // The first file must not be asked for again.
        try FileManager.default.removeItem(at: server.appendingPathComponent("config.json"))
        try content.write(to: weights)
        try await download(package)
        XCTAssertTrue(package.isInstalled)
    }

    func testIncompleteFolderIsReplaced() async throws {
        let package = try package()
        try write("cut", to: folder.appendingPathComponent("config.json"))
        XCTAssertFalse(package.isInstalled)
        try await download(package)
        XCTAssertTrue(package.isInstalled)
    }
}

import CryptoKit
import Foundation

/// Downloads the models that are missing. Finished files are kept, so a stopped download carries on
/// with the next file. A model appears in its folder only once all of its files are there and correct.
public final class ModelDownloader: NSObject, URLSessionDownloadDelegate, @unchecked Sendable {
    public enum Failure: LocalizedError {
        case noSpace(Int64)
        case refused(Int)
        case damaged(String)

        public var errorDescription: String? {
            switch self {
            case .noSpace(let bytes): "Not enough disk space. Free up \(ModelDownloader.text(bytes)) and try again"
            case .refused(let status): "The download server answered with error \(status). Try again later"
            case .damaged(let file): "\(file) arrived damaged. Try again"
            }
        }
    }

    private let packages: [ModelPackage]
    private let retryDelay: Duration
    private lazy var session: URLSession = {
        let configuration = URLSessionConfiguration.ephemeral
        // Without Wi-Fi, a download waits for it to come back instead of failing.
        configuration.waitsForConnectivity = true
        return URLSession(configuration: configuration, delegate: self, delegateQueue: nil)
    }()

    // Used from the session's queue and from `run`.
    private let lock = NSLock()
    private var waiting: CheckedContinuation<URL, Error>?
    private var landing: URL?
    private var onBytes: ((Int64) -> Void)?

    public convenience override init() { self.init(ModelPackage.required) }

    public init(_ packages: [ModelPackage], retryDelay: Duration = .seconds(3)) {
        self.packages = packages.filter { !$0.isInstalled }
        self.retryDelay = retryDelay
    }

    public static func text(_ bytes: Int64) -> String {
        ByteCountFormatter.string(fromByteCount: bytes, countStyle: .file)
    }

    /// What is still missing, in bytes. 0 means there is nothing to download.
    public var size: Int64 { packages.reduce(0) { $0 + $1.size } }

    /// `progress` runs from 0 to 1 and can be called on any thread.
    public func run(progress: @escaping @Sendable (Double) -> Void) async throws {
        defer { session.finishTasksAndInvalidate() }
        let total = Double(max(size, 1))
        var done: Int64 = 0
        try checkSpace()
        for package in packages {
            let partial = package.folder.appendingPathExtension("download")
            for file in package.files {
                let target = partial.appendingPathComponent(file.path)
                if try !Self.isCorrect(target, file) {
                    let before = done
                    try await fetch(file, from: package.source, to: target) { progress(Double(before + $0) / total) }
                }
                done += file.size
                progress(Double(done) / total)
            }
            try? FileManager.default.removeItem(at: package.folder)
            try FileManager.default.moveItem(at: partial, to: package.folder)
        }
    }

    private func checkSpace() throws {
        guard let folder = packages.first?.folder.deletingLastPathComponent() else { return }
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        let free = try folder.resourceValues(forKeys: [.volumeAvailableCapacityForImportantUsageKey])
            .volumeAvailableCapacityForImportantUsage ?? .max
        // The rest is what macOS needs to prepare the speech model for the Neural Engine.
        let needed = size + 1_000_000_000
        if free < needed { throw Failure.noSpace(needed - free) }
    }

    private func fetch(
        _ file: ModelPackage.File, from source: URL, to target: URL, onBytes: @escaping (Int64) -> Void
    ) async throws {
        try FileManager.default.createDirectory(
            at: target.deletingLastPathComponent(), withIntermediateDirectories: true)
        var resumeData: Data?
        var attempt = 1
        while true {
            do {
                let arrived = try await download(source.appendingPathComponent(file.path), resumeData, onBytes)
                defer { try? FileManager.default.removeItem(at: arrived) }
                guard try Self.isCorrect(arrived, file) else { throw Failure.damaged(file.path) }
                try? FileManager.default.removeItem(at: target)
                try FileManager.default.moveItem(at: arrived, to: target)
                return
            } catch {
                try Task.checkCancellation()
                if attempt == 5 { throw error }
                attempt += 1
                // Carries on where a dropped connection left off.
                resumeData = (error as? URLError)?.downloadTaskResumeData
                try await Task.sleep(for: retryDelay)
            }
        }
    }

    private func download(_ url: URL, _ resumeData: Data?, _ onBytes: @escaping (Int64) -> Void) async throws -> URL {
        let task = resumeData.map(session.downloadTask(withResumeData:)) ?? session.downloadTask(with: url)
        return try await withTaskCancellationHandler {
            try await withCheckedThrowingContinuation { continuation in
                lock.withLock {
                    waiting = continuation
                    landing = nil
                    self.onBytes = onBytes
                }
                task.resume()
            }
        } onCancel: {
            task.cancel()
        }
    }

    static func isCorrect(_ url: URL, _ file: ModelPackage.File) throws -> Bool {
        guard ModelPackage.size(of: url) == file.size else { return false }
        let handle = try FileHandle(forReadingFrom: url)
        defer { try? handle.close() }
        var hash = SHA256()
        // The pool frees each part right away. Without it, the whole file stays in memory.
        while try autoreleasepool(invoking: {
            guard let part = try handle.read(upToCount: 8 << 20), !part.isEmpty else { return false }
            hash.update(data: part)
            return true
        }) {}
        return hash.finalize().map { String(format: "%02x", $0) }.joined() == file.sha256
    }

    // MARK: URLSessionDownloadDelegate

    public func urlSession(
        _ session: URLSession, downloadTask: URLSessionDownloadTask, didWriteData bytesWritten: Int64,
        totalBytesWritten: Int64, totalBytesExpectedToWrite: Int64
    ) {
        lock.withLock { onBytes }?(totalBytesWritten)
    }

    public func urlSession(
        _ session: URLSession, downloadTask: URLSessionDownloadTask, didFinishDownloadingTo location: URL
    ) {
        // The file is deleted as soon as this returns.
        let kept = FileManager.default.temporaryDirectory.appendingPathComponent("LocalFlow-\(UUID().uuidString)")
        guard (try? FileManager.default.moveItem(at: location, to: kept)) != nil else { return }
        lock.withLock { landing = kept }
    }

    public func urlSession(_ session: URLSession, task: URLSessionTask, didCompleteWithError error: Error?) {
        let (continuation, file) = lock.withLock {
            defer { waiting = nil }
            return (waiting, landing)
        }
        let status = (task.response as? HTTPURLResponse)?.statusCode ?? 200
        if let error {
            continuation?.resume(throwing: error)
        } else if !(200..<300).contains(status) {
            if let file { try? FileManager.default.removeItem(at: file) }
            continuation?.resume(throwing: Failure.refused(status))
        } else if let file {
            continuation?.resume(returning: file)
        } else {
            continuation?.resume(throwing: CocoaError(.fileWriteUnknown))
        }
    }
}

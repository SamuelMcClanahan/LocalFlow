import FluidAudio
import Foundation

/// Speech to text with Fluid Speech Pro on the Neural Engine. Input is 16 kHz mono.
public actor Transcriber {
    private var manager: AsrManager?
    private var loading: Task<AsrManager, Error>?

    public init() {}

    public func load() async throws {
        _ = try await loadedManager()
    }

    private func loadedManager() async throws -> AsrManager {
        if let manager { return manager }
        if let loading { return try await loading.value }
        let task = Task {
            let models = try await AsrModels.loadLocalOnly(from: Paths.speechModel, version: .fluidParakeetPro)
            let manager = AsrManager()
            try await manager.initialize(models: models)
            return manager
        }
        loading = task
        defer { loading = nil }
        let result = try await task.value
        manager = result
        return result
    }

    public func transcribe(_ samples: [Float]) async throws -> String {
        guard AudioCheck.hasSpeechLevel(samples) else { return "" }
        let manager = try await loadedManager()
        // The model rejects clips under about a second, so pad short ones with silence.
        var padded = samples
        if padded.count < 24_000 { padded += [Float](repeating: 0, count: 24_000 - padded.count) }
        try await manager.resetDecoderState()
        return try await manager.transcribe(padded).text.trimmingCharacters(in: .whitespacesAndNewlines)
    }
}

public enum AudioCheck {
    /// False when the microphone delivered nothing at all. Even a quiet room has some noise.
    public static func hasSound(_ samples: [Float]) -> Bool { samples.contains { $0 != 0 } }

    /// True when some 100 ms stretch is louder than room silence. Speech models invent
    /// words like "Okay." for silent recordings.
    public static func hasSpeechLevel(_ samples: [Float], threshold: Float = 0.0013) -> Bool {
        let window = 1_600
        var start = 0
        while start + window <= samples.count {
            var sum: Float = 0
            for i in start..<(start + window) { sum += samples[i] * samples[i] }
            if (sum / Float(window)).squareRoot() >= threshold { return true }
            start += window
        }
        return false
    }
}

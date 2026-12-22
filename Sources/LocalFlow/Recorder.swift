import AVFoundation

/// Records the default microphone as 16 kHz mono. The microphone is open only while dictating.
final class Recorder: @unchecked Sendable {
    enum Failure: LocalizedError {
        case noMicrophone
        var errorDescription: String? { "No microphone available" }
    }

    /// Called on an audio thread with the loudness of each chunk, 0 to 1.
    var onLevel: (@Sendable (Float) -> Void)?

    private let queue = DispatchQueue(label: "LocalFlow.recorder", qos: .userInteractive)
    private let lock = NSLock()
    private var samples: [Float] = []
    private var engine: AVAudioEngine?
    private static let maxSamples = 16_000 * 60 * 10

    func start() async throws {
        try await withCheckedThrowingContinuation { (done: CheckedContinuation<Void, Error>) in
            queue.async { done.resume(with: Result { try self.open() }) }
        }
    }

    /// Stops and returns the audio. Keeps listening briefly so the last word isn't clipped.
    func stop(tail: TimeInterval = 0.15) async -> [Float] {
        await withCheckedContinuation { done in
            queue.asyncAfter(deadline: .now() + tail) {
                self.close()
                done.resume(returning: self.lock.withLock {
                    defer { self.samples = [] }
                    return self.samples
                })
            }
        }
    }

    private func open() throws {
        close()
        lock.withLock { samples = [] }
        // A new engine each time follows changes of the default microphone.
        let engine = AVAudioEngine()
        let input = engine.inputNode
        let format = input.outputFormat(forBus: 0)
        let target = AVAudioFormat(commonFormat: .pcmFormatFloat32, sampleRate: 16_000, channels: 1, interleaved: false)!
        guard format.sampleRate > 0, format.channelCount > 0,
            let converter = AVAudioConverter(from: format, to: target)
        else { throw Failure.noMicrophone }
        converter.downmix = true
        input.installTap(onBus: 0, bufferSize: 2_048, format: format) { [weak self] buffer, _ in
            self?.append(buffer, using: converter, target: target)
        }
        engine.prepare()
        do { try engine.start() } catch {
            input.removeTap(onBus: 0)
            throw error
        }
        self.engine = engine
    }

    private func close() {
        engine?.inputNode.removeTap(onBus: 0)
        engine?.stop()
        engine = nil
    }

    private func append(_ buffer: AVAudioPCMBuffer, using converter: AVAudioConverter, target: AVAudioFormat) {
        let capacity = AVAudioFrameCount(Double(buffer.frameLength) * target.sampleRate / buffer.format.sampleRate) + 64
        guard let output = AVAudioPCMBuffer(pcmFormat: target, frameCapacity: capacity) else { return }
        var given = false
        converter.convert(to: output, error: nil) { _, status in
            status.pointee = given ? .noDataNow : .haveData
            defer { given = true }
            return given ? nil : buffer
        }
        guard output.frameLength > 0, let data = output.floatChannelData?[0] else { return }
        let chunk = UnsafeBufferPointer(start: data, count: Int(output.frameLength))
        lock.withLock { if samples.count < Self.maxSamples { samples.append(contentsOf: chunk) } }
        let power = chunk.reduce(0) { $0 + $1 * $1 } / Float(chunk.count)
        let decibels = 10 * log10(max(power, 1e-9))
        onLevel?(min(max((decibels + 55) / 45, 0), 1))
    }
}

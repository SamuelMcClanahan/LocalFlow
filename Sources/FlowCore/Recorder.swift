import AVFoundation

/// Records one microphone as 16 kHz mono. The microphone is open only while dictating.
public final class Recorder: NSObject, AVCaptureAudioDataOutputSampleBufferDelegate, @unchecked Sendable {
    public enum Failure: LocalizedError, Equatable {
        case noMicrophone
        case notWorking(String)
        case noSound(String)
        public var errorDescription: String? {
            switch self {
            case .noMicrophone: "No microphone available"
            case .notWorking(let name): "\(name) isn't working"
            case .noSound(let name): "No sound from \(name)"
            }
        }
    }

    public struct Recording: Sendable {
        public let samples: [Float]
        public let microphone: Microphone?
        /// What stopped the microphone early, such as being unplugged.
        public let failure: Error?

        /// The audio, including what was said before a failure. Throws the reason if there is none.
        public func heard() throws -> [Float] {
            if AudioCheck.hasSound(samples) { return samples }
            throw failure ?? Failure.noSound(microphone?.name ?? "the microphone")
        }
    }

    /// Called on an audio thread with the loudness of each chunk, 0 to 1.
    public var onLevel: (@Sendable (Float) -> Void)?

    private let control = DispatchQueue(label: "LocalFlow.recorder", qos: .userInteractive)
    private let audio = DispatchQueue(label: "LocalFlow.recorder.audio", qos: .userInteractive)
    private var session: AVCaptureSession?
    private var microphone: Microphone?
    private var observers: [NSObjectProtocol] = []
    // Used only on `audio`.
    private var samples: [Float] = []
    private var failure: Error?
    /// Changes whenever a recording's results are taken, so its late failures can be ignored.
    private var generation = 0
    private static let maxSamples = 16_000 * 60 * 10
    private static let format: [String: Any] = [
        AVFormatIDKey: kAudioFormatLinearPCM, AVSampleRateKey: 16_000, AVNumberOfChannelsKey: 1,
        AVLinearPCMBitDepthKey: 32, AVLinearPCMIsFloatKey: true, AVLinearPCMIsBigEndianKey: false,
        AVLinearPCMIsNonInterleaved: false,
    ]

    public override init() {}

    /// `chosen` is a microphone ID, or nil to pick one automatically. `onFailure` is called on an
    /// audio thread if the microphone stops by itself; `stop` still returns the audio before that.
    public func start(microphone chosen: String? = nil, onFailure: @escaping @Sendable () -> Void = {}) async throws {
        try await withCheckedThrowingContinuation { (done: CheckedContinuation<Void, Error>) in
            control.async { done.resume(with: Result { try self.open(chosen, onFailure) }) }
        }
    }

    /// Stops and returns the audio. Keeps listening briefly so the last word isn't clipped.
    public func stop(tail: TimeInterval = 0.15) async -> Recording {
        await withCheckedContinuation { done in
            control.asyncAfter(deadline: .now() + tail) {
                self.close()
                let (samples, failure) = self.takeResults()
                done.resume(returning: Recording(samples: samples, microphone: self.microphone, failure: failure))
            }
        }
    }

    private func open(_ chosen: String?, _ onFailure: @escaping @Sendable () -> Void) throws {
        close()
        _ = takeResults()
        microphone = Microphone.toUse(chosen: chosen)
        guard let microphone, let device = AVCaptureDevice(uniqueID: microphone.id) else { throw Failure.noMicrophone }
        let session = AVCaptureSession()
        let input = try AVCaptureDeviceInput(device: device)
        let output = AVCaptureAudioDataOutput()
        output.audioSettings = Self.format
        output.setSampleBufferDelegate(self, queue: audio)
        guard session.canAddInput(input), session.canAddOutput(output) else { throw Failure.noMicrophone }
        session.addInput(input)
        session.addOutput(output)
        watch(session, device: device, name: microphone.name, onFailure: onFailure)
        self.session = session
        session.startRunning()
        guard session.isRunning else {
            close()
            throw Failure.notWorking(microphone.name)
        }
    }

    /// Sessions post their problems, even failing to start, instead of throwing them.
    func watch(
        _ session: AVCaptureSession, device: AVCaptureDevice?, name: String, onFailure: @escaping @Sendable () -> Void
    ) {
        let watched = audio.sync { generation }
        var sources: [(Notification.Name, AnyObject)] = [(AVCaptureSession.runtimeErrorNotification, session)]
        if let device { sources.append((AVCaptureDevice.wasDisconnectedNotification, device)) }
        observers = sources.map { event, object in
            NotificationCenter.default.addObserver(forName: event, object: object, queue: nil) { [weak self] note in
                NSLog("LocalFlow: \(name) failed: \(note.userInfo?[AVCaptureSessionErrorKey] ?? event.rawValue)")
                self?.audio.async {
                    guard let self, self.generation == watched else { return }
                    self.failure = Failure.notWorking(name)
                    onFailure()
                }
            }
        }
    }

    private func close() {
        session?.stopRunning()
        session = nil
        observers.forEach(NotificationCenter.default.removeObserver)
        observers = []
    }

    private func takeResults() -> (samples: [Float], failure: Error?) {
        audio.sync {
            defer {
                (samples, failure) = ([], nil)
                generation += 1
            }
            return (samples, failure)
        }
    }

    public func captureOutput(_: AVCaptureOutput, didOutput buffer: CMSampleBuffer, from _: AVCaptureConnection) {
        try? buffer.withAudioBufferList { list, _ in
            for part in list {
                let chunk = UnsafeBufferPointer<Float>(part)
                guard !chunk.isEmpty else { continue }
                if samples.count < Self.maxSamples { samples.append(contentsOf: chunk) }
                let power = chunk.reduce(0) { $0 + $1 * $1 } / Float(chunk.count)
                let decibels = 10 * log10(max(power, 1e-9))
                onLevel?(min(max((decibels + 55) / 45, 0), 1))
            }
        }
    }
}

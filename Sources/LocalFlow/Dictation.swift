import AppKit
import FlowCore

/// Runs one dictation from key press to pasted text.
@MainActor
final class Dictation {
    private(set) var recent: [String] = []
    private(set) var speechReady = false
    var onChange: (() -> Void)?
    var isRecording: Bool { recording != nil }

    private let hud = HUD()
    private let recorder = Recorder()
    private let transcriber = Transcriber()
    private let cleaner = Cleaner()
    private var recording: Task<Void, Error>?
    /// Finishes once the previous recording has handed over its audio and closed the microphone.
    private var microphoneClosed: Task<Void, Never>?
    private var jobs: [UUID: Task<Void, Never>] = [:]
    private var lastJob: Task<Void, Never>?

    init() {
        recorder.onLevel = { [weak self] level in
            Task { @MainActor in self?.hud.level(level) }
        }
    }

    func loadSpeech() async {
        do {
            try await transcriber.load()
            speechReady = true
        } catch {
            NSLog("LocalFlow: speech model failed to load: \(error)")
            hud.show(.message("Speech model failed to load"))
        }
        onChange?()
    }

    func tell(_ text: String, seconds: TimeInterval = 2.5) {
        hud.show(.message(text), seconds: seconds)
    }

    func perform(_ action: HotkeyMachine.Action) {
        switch action {
        case .start: start()
        case .lock: hud.show(.listening(handsFree: true))
        case .waitForSecondTap: break
        case .cancel: cancelRecording()
        case .finish: finish()
        }
    }

    /// Escape drops text that is still being worked on.
    func cancelJobs() {
        guard !jobs.isEmpty else { return }
        jobs.values.forEach { $0.cancel() }
        if !isRecording { hud.show(.message("Cancelled")) }
    }

    private func start() {
        hud.show(.listening(handsFree: false))
        recording = Task { [recorder, microphoneClosed] in
            await microphoneClosed?.value
            try await recorder.start()
        }
        // Loads while the user is still talking.
        if Settings.cleanup { Task { try? await cleaner.load() } }
        onChange?()
    }

    private func cancelRecording() {
        guard let opening = recording else { return }
        recording = nil
        hud.show(jobs.isEmpty ? .hidden : .working)
        microphoneClosed = Task { [recorder] in
            _ = try? await opening.value
            _ = await recorder.stop(tail: 0)
        }
        onChange?()
    }

    private func finish() {
        guard let opening = recording else { return }
        recording = nil
        hud.show(.working)
        onChange?()
        let appName = NSWorkspace.shared.frontmostApplication?.localizedName
        // Stop right away, even when an earlier dictation is still being cleaned.
        let audio = Task { [recorder] in
            try await opening.value
            return await recorder.stop()
        }
        microphoneClosed = Task { _ = try? await audio.value }
        enqueue { [weak self] in await self?.process(audio, appName: appName) }
    }

    private func process(_ audio: Task<[Float], Error>, appName: String?) async {
        do {
            let samples = try await audio.value
            let raw = try await transcriber.transcribe(samples)
            try Task.checkCancellation()
            guard !raw.isEmpty else { return report("Didn't hear anything") }
            var text = raw
            if Settings.cleanup {
                do { text = try await cleaner.clean(raw, appName: appName) } catch is CancellationError {
                    throw CancellationError()
                } catch { NSLog("LocalFlow: cleanup failed, using raw text: \(error)") }
            }
            try Task.checkCancellation()
            text = PersonalDictionary.load().apply(to: text)
            recent = Array(([text] + recent).prefix(10))
            onChange?()
            switch Inserter.insert(text) {
            case .pasted: if !isRecording { hud.show(.hidden) }
            case .copiedOnly: report("Copied. Press ⌘V to paste")
            }
        } catch is CancellationError {
        } catch {
            NSLog("LocalFlow: dictation failed: \(error)")
            report(error.localizedDescription)
        }
    }

    private func report(_ text: String) {
        if !isRecording { hud.show(.message(text)) }
    }

    /// Runs jobs one after another so dictations are pasted in the order they were spoken.
    private func enqueue(_ work: @escaping @MainActor () async -> Void) {
        let id = UUID()
        let previous = lastJob
        let job = Task { [weak self] in
            await previous?.value
            await work()
            self?.jobs[id] = nil
        }
        jobs[id] = job
        lastJob = job
    }
}

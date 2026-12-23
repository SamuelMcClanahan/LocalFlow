import AppKit
import FlowCore

/// What Dictation needs from a recorder, so tests can run without a microphone.
protocol AudioSource: AnyObject, Sendable {
    var onLevel: (@Sendable (Float) -> Void)? { get set }
    func start(microphone chosen: String?, onFailure: @escaping @Sendable () -> Void) async throws
    func stop(tail: TimeInterval) async -> Recorder.Recording
}

extension Recorder: AudioSource {}

/// What editing needs from the models and the app in front, so tests can run without them.
@MainActor
protocol EditingTools {
    func load() async throws
    func transcribe(_ samples: [Float]) async throws -> String
    func selection() async -> Selection?
    func edit(_ text: String, command: String) async throws -> String
    func replace(_ selection: Selection, with text: String) async throws -> Inserter.Outcome
}

private struct RealTools: EditingTools {
    let transcriber: Transcriber
    private let editor = Editor()

    init(_ transcriber: Transcriber) { self.transcriber = transcriber }

    func load() async throws { try await editor.load() }
    func transcribe(_ samples: [Float]) async throws -> String { try await transcriber.transcribe(samples) }
    func selection() async -> Selection? { await Selection.read() }
    func edit(_ text: String, command: String) async throws -> String { try await editor.edit(text, command: command) }
    func replace(_ selection: Selection, with text: String) async throws -> Inserter.Outcome {
        try await Inserter.replace(selection, with: text)
    }
}

/// Runs one dictation from key press to pasted text, or one spoken edit of the selected text.
@MainActor
final class Dictation {
    private(set) var recent: [String] = []
    private(set) var speechReady = false
    private(set) var speechFailed = false
    var onChange: (() -> Void)?
    /// The microphone failed, so a held key or hands-free mode no longer means anything.
    var onMicrophoneLost: (() -> Void)?
    var isRecording: Bool { recording != nil }

    private let hud = HUD()
    private let recorder: AudioSource
    private let transcriber = Transcriber()
    private let cleaner = Cleaner()
    private let editing: EditingTools
    private var recording: Task<Void, Error>?
    /// What the current recording, or else the last one, is for.
    private var purpose = Purpose.dictation
    /// Identifies the current recording, so a late failure from an earlier one can't end it.
    private var recordingID = 0
    /// Finishes once the previous recording has handed over its audio and closed the microphone.
    private var microphoneClosed: Task<Void, Never>?
    private var jobs: [UUID: Task<Void, Never>] = [:]
    private var lastJob: Task<Void, Never>?

    init(recorder: AudioSource = Recorder(), editing: EditingTools? = nil) {
        self.recorder = recorder
        self.editing = editing ?? RealTools(transcriber)
        recorder.onLevel = { [weak self] level in
            Task { @MainActor in self?.hud.level(level) }
        }
    }

    func loadSpeech() async {
        do {
            try await transcriber.load()
            speechReady = true
        } catch {
            speechFailed = true
            NSLog("LocalFlow: speech model failed to load: \(error)")
            hud.show(.message("Speech model failed to load"))
        }
        onChange?()
    }

    func tell(_ text: String, seconds: TimeInterval = 2.5) {
        hud.show(.message(text), seconds: seconds)
    }

    func perform(_ action: HotkeyMachine.Action, for purpose: Purpose = .dictation) {
        switch action {
        case .start: start(purpose)
        case .lock: if isRecording { hud.show(.listening(purpose, handsFree: true)) }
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

    private func start(_ purpose: Purpose) {
        self.purpose = purpose
        hud.show(.listening(purpose, handsFree: false))
        recordingID += 1
        let id = recordingID
        let opening = Task { [weak self, recorder, microphoneClosed] in
            await microphoneClosed?.value
            try await recorder.start(microphone: Settings.microphone) {
                Task { @MainActor in self?.microphoneFailed(id) }
            }
        }
        recording = opening
        Task { [weak self] in
            do { try await opening.value } catch { self?.startFailed(opening, error) }
        }
        // Loads while the user is still talking.
        switch purpose {
        case .dictation: if Settings.cleanup { Task { try? await cleaner.load() } }
        case .editing: Task { try? await editing.load() }
        }
        onChange?()
    }

    /// Says so right away instead of letting the user talk to a closed microphone.
    private func startFailed(_ opening: Task<Void, Error>, _ error: Error) {
        NSLog("LocalFlow: microphone failed to start: \(error)")
        // If the key was already released, the dictation's own job reports the error.
        guard recording == opening else { return }
        recording = nil
        report(error.localizedDescription, seconds: 5)
        onMicrophoneLost?()
        onChange?()
    }

    /// Ends the dictation with whatever was said before the microphone stopped.
    private func microphoneFailed(_ id: Int) {
        guard isRecording, id == recordingID else { return }
        finish()
        onMicrophoneLost?()
    }

    private func cancelRecording() {
        guard let opening = recording else { return }
        recording = nil
        hud.show(jobs.isEmpty ? .hidden : .working(purpose))
        microphoneClosed = Task { [recorder] in
            _ = try? await opening.value
            _ = await recorder.stop(tail: 0)
        }
        onChange?()
    }

    private func finish() {
        guard let opening = recording else { return }
        recording = nil
        hud.show(.working(purpose))
        onChange?()
        let app = NSWorkspace.shared.frontmostApplication
        let style = Settings.style(in: app?.bundleIdentifier)
        // Stop right away, even when an earlier dictation is still being cleaned.
        let audio = Task { [recorder] in
            try await opening.value
            return await recorder.stop(tail: 0.15)
        }
        microphoneClosed = Task { _ = try? await audio.value }
        switch purpose {
        case .dictation: enqueue { [weak self] in await self?.process(audio, app: app, style: style) }
        case .editing: enqueue { [weak self] in await self?.edit(audio) }
        }
    }

    private func process(
        _ audio: Task<Recorder.Recording, Error>, app: NSRunningApplication?, style: WritingStyle
    ) async {
        do {
            let recorded = try await audio.value
            let raw = try await transcriber.transcribe(recorded.heard())
            try Task.checkCancellation()
            guard !raw.isEmpty else { return report("Didn't hear anything") }
            let text = try await cleaner.write(raw, style: style, cleanup: Settings.cleanup, appName: app?.localizedName)
            try Task.checkCancellation()
            remember(text)
            switch Inserter.insert(text) {
            case .pasted:
                if let failure = recorded.failure {
                    report(failure.localizedDescription, seconds: 5)
                } else if !isRecording { hud.show(.hidden) }
            case .copiedOnly: report("Copied. Press ⌘V to paste")
            }
        } catch is CancellationError {
        } catch {
            NSLog("LocalFlow: dictation failed: \(error)")
            report(error.localizedDescription, seconds: 5)
        }
    }

    /// Changes the selected text as spoken. Whatever goes wrong, the text stays as it was.
    private func edit(_ audio: Task<Recorder.Recording, Error>) async {
        do {
            let selection = await editing.selection()
            let command = try await editing.transcribe(audio.value.heard())
            try Task.checkCancellation()
            guard let selection else { return report("Select some text first") }
            guard !command.isEmpty else { return report("Didn't hear anything") }
            let text = try await editing.edit(selection.text, command: command)
            try Task.checkCancellation()
            guard text != selection.text else { return report("Nothing to change") }
            let outcome = try await editing.replace(selection, with: text)
            remember(text)
            switch outcome {
            case .pasted: if !isRecording { hud.show(.hidden) }
            case .copiedOnly: report("The selection changed. Press ⌘V to paste the edit", seconds: 5)
            }
        } catch is CancellationError {
        } catch {
            NSLog("LocalFlow: edit failed: \(error)")
            report(error.localizedDescription, seconds: 5)
        }
    }

    private func remember(_ text: String) {
        recent = Array(([text] + recent).prefix(10))
        onChange?()
    }

    private func report(_ text: String, seconds: TimeInterval = 2.5) {
        if !isRecording { hud.show(.message(text), seconds: seconds) }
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

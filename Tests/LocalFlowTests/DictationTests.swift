import XCTest
@testable import FlowCore
@testable import LocalFlow

private final class FakeRecorder: AudioSource, @unchecked Sendable {
    var onLevel: (@Sendable (Float) -> Void)?
    /// One per recording, in order.
    private(set) var failures: [@Sendable () -> Void] = []
    var startError: Error?
    private(set) var stops = 0
    /// What the microphone hears. Nil when it doesn't work.
    var samples: [Float]?

    @MainActor func start(microphone chosen: String?, onFailure: @escaping @Sendable () -> Void) async throws {
        if let startError { throw startError }
        failures.append(onFailure)
    }
    func stop(tail: TimeInterval) async -> Recorder.Recording {
        stops += 1
        if let samples { return Recorder.Recording(samples: samples, microphone: nil, failure: nil) }
        return Recorder.Recording(samples: [], microphone: nil, failure: Recorder.Failure.notWorking("Fake"))
    }
}

@MainActor
private final class FakeTools: EditingTools {
    var command = "make it shorter"
    var selected: String? = "a long text"
    var answer: Result<String, Error> = .success("short")
    var outcome = Inserter.Outcome.pasted
    private(set) var asked: [String] = []
    private(set) var replaced: [String] = []

    func load() async throws {}
    func transcribe(_ samples: [Float]) async throws -> String { command }
    func selection() async -> Selection? { selected.map { Selection(text: $0) } }
    func edit(_ text: String, command: String) async throws -> String {
        asked.append("\(command): \(text)")
        try await Task.sleep(for: .milliseconds(50))
        return try answer.get()
    }
    func replace(_ selection: Selection, with text: String) async throws -> Inserter.Outcome {
        replaced.append("\(selection.text) -> \(text)")
        return outcome
    }
}

@MainActor
final class EditingFlowTests: XCTestCase {
    private let recorder = FakeRecorder()
    private let tools = FakeTools()
    private lazy var dictation = Dictation(recorder: recorder, editing: tools)

    override func setUp() async throws { recorder.samples = [0.1, 0.2] }

    private func speak() async throws {
        dictation.perform(.start, for: .editing)
        dictation.perform(.finish, for: .editing)
        try await Task.sleep(for: .milliseconds(300))
    }

    func testReplacesTheSelection() async throws {
        try await speak()
        XCTAssertEqual(tools.asked, ["make it shorter: a long text"])
        XCTAssertEqual(tools.replaced, ["a long text -> short"])
        XCTAssertEqual(dictation.recent, ["short"])
    }

    func testAnEditThatCouldNotBePastedStaysInTheMenu() async throws {
        tools.outcome = .copiedOnly
        try await speak()
        XCTAssertEqual(dictation.recent, ["short"])
    }

    func testAFailedEditLeavesTheSelectionAlone() async throws {
        tools.answer = .failure(Editor.Failure.noAnswer)
        try await speak()
        XCTAssertEqual(tools.asked.count, 1)
        XCTAssertEqual(tools.replaced, [])
        XCTAssertEqual(dictation.recent, [])
    }

    func testNothingToDo() async throws {
        tools.answer = .success("a long text")
        try await speak()
        XCTAssertEqual(tools.replaced, [], "the same text is not pasted again")
        tools.selected = nil
        try await speak()
        tools.selected = "a long text"
        tools.command = ""
        try await speak()
        XCTAssertEqual(tools.asked.count, 1, "no selection or no words means nothing to ask the model")
        XCTAssertEqual(tools.replaced, [])
    }

    func testABrokenMicrophoneLeavesTheSelectionAlone() async throws {
        recorder.samples = nil
        try await speak()
        XCTAssertEqual(tools.asked, [])
        XCTAssertEqual(tools.replaced, [])
    }

    func testEscapeStopsAnEdit() async throws {
        dictation.perform(.start, for: .editing)
        dictation.perform(.finish, for: .editing)
        for _ in 0..<100 where tools.asked.isEmpty { try await Task.sleep(for: .milliseconds(5)) }
        dictation.cancelJobs()
        try await Task.sleep(for: .milliseconds(200))
        XCTAssertEqual(tools.asked.count, 1)
        XCTAssertEqual(tools.replaced, [])
    }
}

@MainActor
final class DictationTests: XCTestCase {
    private let recorder = FakeRecorder()
    private lazy var dictation = Dictation(recorder: recorder)
    private var timesLost = 0

    override func setUp() async throws {
        // Not saved. Keeps the cleanup model from loading.
        UserDefaults.standard.register(defaults: ["cleanup": false])
        dictation.onMicrophoneLost = { self.timesLost += 1 }
    }

    private func waitUntil(_ what: String, _ done: () -> Bool) async throws {
        for _ in 0..<200 where !done() { try await Task.sleep(for: .milliseconds(10)) }
        XCTAssertTrue(done(), what)
    }

    func testMicrophoneFailureEndsHandsFreeDictation() async throws {
        dictation.perform(.start)
        dictation.perform(.lock)
        XCTAssertTrue(dictation.isRecording)
        try await waitUntil("the microphone opens") { recorder.failures.count == 1 }
        recorder.failures[0]()
        try await waitUntil("the recording ends by itself") { !dictation.isRecording }
        try await waitUntil("the microphone is closed") { recorder.stops == 1 }
        XCTAssertEqual(timesLost, 1, "the key must be reset")
        dictation.perform(.start)
        XCTAssertTrue(dictation.isRecording, "the next dictation works")
        dictation.perform(.cancel)
    }

    func testLateFailureFromAnEarlierRecordingIsIgnored() async throws {
        dictation.perform(.start)
        try await waitUntil("the first microphone opens") { recorder.failures.count == 1 }
        dictation.perform(.finish)
        dictation.perform(.start)
        try await waitUntil("the second microphone opens") { recorder.failures.count == 2 }

        recorder.failures[0]()
        try await Task.sleep(for: .milliseconds(100))
        XCTAssertTrue(dictation.isRecording, "the second recording must keep going")
        XCTAssertEqual(timesLost, 0)

        recorder.failures[1]()
        try await waitUntil("its own failure still ends it") { !dictation.isRecording }
        XCTAssertEqual(timesLost, 1)
    }

    func testMicrophoneThatFailsToStartEndsDictation() async throws {
        recorder.startError = Recorder.Failure.noMicrophone
        dictation.perform(.start)
        try await waitUntil("the recording ends by itself") { !dictation.isRecording }
        XCTAssertEqual(timesLost, 1)
        dictation.perform(.lock)
        dictation.perform(.finish)
        XCTAssertFalse(dictation.isRecording)
        XCTAssertEqual(recorder.stops, 0)
    }
}

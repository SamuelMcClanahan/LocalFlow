import XCTest
@testable import FlowCore
@testable import LocalFlow

private final class FakeRecorder: AudioSource, @unchecked Sendable {
    var onLevel: (@Sendable (Float) -> Void)?
    /// One per recording, in order.
    private(set) var failures: [@Sendable () -> Void] = []
    var startError: Error?
    private(set) var stops = 0

    @MainActor func start(microphone chosen: String?, onFailure: @escaping @Sendable () -> Void) async throws {
        if let startError { throw startError }
        failures.append(onFailure)
    }
    func stop(tail: TimeInterval) async -> Recorder.Recording {
        stops += 1
        return Recorder.Recording(samples: [], microphone: nil, failure: Recorder.Failure.notWorking("Fake"))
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

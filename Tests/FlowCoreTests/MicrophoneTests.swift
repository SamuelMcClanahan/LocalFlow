import AVFoundation
import XCTest
@testable import FlowCore

final class MicrophoneTests: XCTestCase {
    private let mac = Microphone(id: "mac", name: "MacBook Pro Microphone", isBuiltIn: true)
    private let airPods = Microphone(id: "pods", name: "AirPods Pro")
    private let phone = Microphone(id: "phone", name: "iPhone Microphone")
    private var all: [Microphone] { [phone, airPods, mac] }

    private func pick(_ chosen: String?, _ from: [Microphone], lidClosed: Bool = false) -> Microphone? {
        Microphone.pick(chosen: chosen, from: from, systemDefault: "pods", lidClosed: lidClosed)
    }

    func testAutomaticPrefersTheMacOverTheSystemDefault() { XCTAssertEqual(pick(nil, all), mac) }

    func testAutomaticSkipsTheMacWhenItsLidIsClosed() { XCTAssertEqual(pick(nil, all, lidClosed: true), airPods) }

    func testAutomaticWithoutABuiltInMicrophone() {
        XCTAssertEqual(pick(nil, [phone, airPods]), airPods)
        XCTAssertEqual(pick(nil, [phone]), phone)
        XCTAssertNil(pick(nil, []))
        XCTAssertNil(pick(nil, [mac], lidClosed: true))
    }

    func testChosenMicrophoneWinsUntilUnplugged() {
        XCTAssertEqual(pick("phone", all), phone)
        XCTAssertEqual(pick("phone", [airPods, mac]), mac)
    }

    func testRecordingExplainsWhyNothingWasHeard() throws {
        let unplugged = Recorder.Failure.notWorking("AirPods Pro")
        func recording(_ samples: [Float], _ failure: Error?) -> Recorder.Recording {
            Recorder.Recording(samples: samples, microphone: airPods, failure: failure)
        }
        XCTAssertThrowsError(try recording([0, 0], nil).heard()) {
            XCTAssertEqual($0 as? Recorder.Failure, .noSound("AirPods Pro"))
        }
        XCTAssertThrowsError(try recording([], unplugged).heard()) {
            XCTAssertEqual($0 as? Recorder.Failure, unplugged)
        }
        XCTAssertEqual(try recording([0.1], unplugged).heard(), [0.1], "speech before a failure is kept")
    }

    /// Uses a session with no microphone attached, so it needs no permission.
    func testRecorderReportsARuntimeFailureRightAway() async {
        let recorder = Recorder()
        let reported = expectation(description: "onFailure is called before stop")
        let session = AVCaptureSession()
        recorder.watch(session, device: nil, name: "AirPods Pro") { reported.fulfill() }
        NotificationCenter.default.post(name: AVCaptureSession.runtimeErrorNotification, object: session)
        await fulfillment(of: [reported], timeout: 2)
        let recording = await recorder.stop(tail: 0)
        XCTAssertEqual(recording.failure as? Recorder.Failure, .notWorking("AirPods Pro"))
        let next = await recorder.stop(tail: 0)
        XCTAssertNil(next.failure, "a failure belongs to one recording only")
    }

    func testReadsTheMicrophoneChosenInTheApp() throws {
        let domain = "local.localflow.tests.\(UUID().uuidString)"
        let defaults = try XCTUnwrap(UserDefaults(suiteName: domain))
        defer { defaults.removePersistentDomain(forName: domain) }
        XCTAssertNil(Microphone.chosenInApp(domain: domain))
        defaults.set("pods", forKey: Microphone.settingKey)
        XCTAssertEqual(Microphone.chosenInApp(domain: domain), "pods")
    }

    func testDeadMicrophoneIsNotSilence() {
        XCTAssertFalse(AudioCheck.hasSound([]))
        XCTAssertFalse(AudioCheck.hasSound([Float](repeating: 0, count: 35_108)))
        XCTAssertTrue(AudioCheck.hasSound([0, 0, 0.0001]))
    }
}

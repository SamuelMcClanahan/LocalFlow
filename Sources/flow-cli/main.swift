import AVFoundation
import FlowCore
import Foundation

// flow-cli <audio file>...      transcribe and clean, with timings
// flow-cli --clean "text"...    cleanup only
func footprintMB() -> Int {
    var info = task_vm_info_data_t()
    var count = mach_msg_type_number_t(MemoryLayout<task_vm_info_data_t>.size / MemoryLayout<natural_t>.size)
    _ = withUnsafeMutablePointer(to: &info) {
        $0.withMemoryRebound(to: integer_t.self, capacity: Int(count)) {
            task_info(mach_task_self_, task_flavor_t(TASK_VM_INFO), $0, &count)
        }
    }
    return Int(info.phys_footprint / 1_048_576)
}

func timed<T>(_ label: String, _ work: () async throws -> T) async rethrows -> T {
    let start = Date()
    let value = try await work()
    print(String(format: "  [%@ %.0f ms, %d MB]", label, Date().timeIntervalSince(start) * 1000, footprintMB()))
    return value
}

func samples(_ path: String) throws -> [Float] {
    let file = try AVAudioFile(forReading: URL(fileURLWithPath: path))
    let input = AVAudioPCMBuffer(pcmFormat: file.processingFormat, frameCapacity: AVAudioFrameCount(file.length))!
    try file.read(into: input)
    let format = AVAudioFormat(commonFormat: .pcmFormatFloat32, sampleRate: 16_000, channels: 1, interleaved: false)!
    let converter = AVAudioConverter(from: file.processingFormat, to: format)!
    let output = AVAudioPCMBuffer(
        pcmFormat: format, frameCapacity: AVAudioFrameCount(Double(file.length) * 16_000 / file.processingFormat.sampleRate) + 4_096)!
    var given = false
    converter.convert(to: output, error: nil) { _, status in
        status.pointee = given ? .endOfStream : .haveData
        given = true
        return input
    }
    return Array(UnsafeBufferPointer(start: output.floatChannelData![0], count: Int(output.frameLength)))
}

var arguments = Array(CommandLine.arguments.dropFirst())
let cleaner = Cleaner()
let cleanOnly = arguments.first == "--clean"
if cleanOnly { arguments.removeFirst() }
print("start: \(footprintMB()) MB")
let transcriber = Transcriber()
if !cleanOnly { try await timed("load speech") { try await transcriber.load() } }
try await timed("load cleanup") { try await cleaner.load() }
for argument in arguments {
    var raw = argument
    if !cleanOnly {
        let audio = try samples(argument)
        print(String(format: "\n%@ (%.1f s)", argument, Double(audio.count) / 16_000))
        raw = try await timed("speech") { try await transcriber.transcribe(audio) }
    }
    print("RAW:   \(raw)")
    let clean = try await timed("cleanup") { try await cleaner.clean(raw) }
    print("CLEAN: \(PersonalDictionary.load().apply(to: clean))")
}
await cleaner.unload()
print("\nafter unloading cleanup: \(footprintMB()) MB")

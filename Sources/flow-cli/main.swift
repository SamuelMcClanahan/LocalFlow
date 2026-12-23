import AVFoundation
import FlowCore
import Foundation

// flow-cli <audio file>...      transcribe and clean, with timings
// flow-cli --clean "text"...    cleanup only
// flow-cli --mic <seconds>      record from the microphone LocalFlow would use, then transcribe and clean
// flow-cli --edit "instruction" "text"   Command Mode on one text
// flow-cli --edits <file>       Command Mode on many, such as Tests/edits.txt
// Add --model <folder> in front of --edit or --edits to try another model.
// Add --style casual|relaxed|formal in front to choose the writing style.
// Downloads the models first if they are missing. LOCALFLOW_SUPPORT=<folder> uses another data folder.
func footprintMB(peak: Bool = false) -> Int {
    var info = task_vm_info_data_t()
    var count = mach_msg_type_number_t(MemoryLayout<task_vm_info_data_t>.size / MemoryLayout<natural_t>.size)
    _ = withUnsafeMutablePointer(to: &info) {
        $0.withMemoryRebound(to: integer_t.self, capacity: Int(count)) {
            task_info(mach_task_self_, task_flavor_t(TASK_VM_INFO), $0, &count)
        }
    }
    return Int((peak ? UInt64(info.ledger_phys_footprint_peak) : info.phys_footprint) / 1_048_576)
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

func record(_ seconds: Double) async throws -> [Float] {
    let recorder = Recorder()
    try await timed("open microphone") { try await recorder.start(microphone: Microphone.chosenInApp()) }
    print("  RECORDING")
    try await Task.sleep(for: .seconds(seconds))
    let recording = await recorder.stop()
    let loudest = recording.samples.map(abs).max() ?? 0
    print("  \(recording.microphone?.name ?? "?"): \(recording.samples.count) samples, loudest \(loudest)")
    return try recording.heard()
}

func download(_ packages: [ModelPackage]) async throws {
    let downloader = ModelDownloader(packages)
    guard downloader.size > 0 else { return }
    print("downloading \(ModelDownloader.text(downloader.size))")
    try await timed("download") {
        try await downloader.run { print(String(format: "\r  %.0f%%", $0 * 100), terminator: "") }
    }
}

func edit(_ edits: [(command: String, text: String)], model: URL?) async throws {
    if model == nil { try await download([.editing]) }
    let editor = Editor(folder: model)
    print("start: \(footprintMB()) MB")
    try await timed("load editing") { try await editor.load() }
    for (command, text) in edits {
        print("\nEDIT:  \(command)\nTEXT:  \(text)")
        do {
            print("DONE:  \(try await timed("edit") { try await editor.edit(text, command: command) })")
        } catch { print("FAILED: \(error.localizedDescription)") }
    }
    await editor.unload()
    // macOS takes the memory back a moment later.
    try await Task.sleep(for: .seconds(1))
    print("\npeak: \(footprintMB(peak: true)) MB, after unloading: \(footprintMB()) MB")
}

var arguments = Array(CommandLine.arguments.dropFirst())
let cleaner = Cleaner()
var style = WritingStyle.formal
if arguments.first == "--style", arguments.count > 1 {
    style = WritingStyle(rawValue: arguments[1]) ?? style
    arguments.removeFirst(2)
}
var editingModel: URL?
if arguments.first == "--model", arguments.count > 1 {
    editingModel = URL(fileURLWithPath: arguments[1], isDirectory: true)
    arguments.removeFirst(2)
}
if arguments.first == "--edit", arguments.count == 3 {
    try await edit([(arguments[1], arguments[2])], model: editingModel)
    exit(0)
}
if arguments.first == "--edits", arguments.count == 2 {
    // An instruction on the first line, then the text. "---" on its own line separates edits.
    let blocks = try String(contentsOfFile: arguments[1], encoding: .utf8).components(separatedBy: "\n---\n")
    try await edit(blocks.map { block in
        let parts = block.split(separator: "\n", maxSplits: 1, omittingEmptySubsequences: false).map(String.init)
        return (parts[0], parts.count > 1 ? parts[1].trimmingCharacters(in: .newlines) : "")
    }, model: editingModel)
    exit(0)
}
let cleanOnly = arguments.first == "--clean"
if cleanOnly { arguments.removeFirst() }
let useMicrophone = arguments.first == "--mic"
try await download(ModelPackage.required)
print("start: \(footprintMB()) MB")
let transcriber = Transcriber()
if !cleanOnly { try await timed("load speech") { try await transcriber.load() } }
try await timed("load cleanup") { try await cleaner.load() }
for argument in arguments {
    var raw = argument
    if !cleanOnly {
        if useMicrophone, argument == "--mic" { continue }
        let audio = try await useMicrophone ? record(Double(argument) ?? 4) : samples(argument)
        print(String(format: "\n%@ (%.1f s)", argument, Double(audio.count) / 16_000))
        raw = try await timed("speech") { try await transcriber.transcribe(audio) }
    }
    print("RAW:   \(raw)")
    let clean = try await timed("cleanup") { try await cleaner.write(raw, style: style) }
    print("CLEAN: \(clean)")
}
await cleaner.unload()
print("\nafter unloading cleanup: \(footprintMB()) MB")

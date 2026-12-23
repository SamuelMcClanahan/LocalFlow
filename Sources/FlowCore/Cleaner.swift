import Foundation
import MLX
import MLXLLM
import MLXLMCommon
import Tokenizers

/// Transcript cleanup with a small fine-tuned language model on the GPU.
/// Loads on demand and frees its memory after `idleSeconds` without use.
public actor Cleaner {
    private var container: ModelContainer?
    private var loading: Task<ModelContainer, Error>?
    private var idleTimer: Task<Void, Never>?
    private let idleSeconds: Double

    public init(idleSeconds: Double = 300) {
        self.idleSeconds = idleSeconds
    }

    public func load() async throws {
        _ = try await loadedContainer()
        scheduleUnload()
    }

    public func unload() {
        idleTimer?.cancel()
        container = nil
        MLX.Memory.clearCache()
    }

    /// From recognized speech to the text to paste: names, cleanup, style, then your own replacements.
    public func write(_ raw: String, style: WritingStyle, cleanup: Bool = true, appName: String? = nil) async throws -> String {
        let dictionary = PersonalDictionary.load()
        let names = Names(dictionary.names)
        var text = names.spell(raw)
        if cleanup {
            do {
                text = names.spell(try await clean(text, appName: appName, names: names.soundingLike(text)))
            } catch is CancellationError {
                throw CancellationError()
            } catch {
                NSLog("LocalFlow: cleanup failed, using raw text: \(error)")
            }
        }
        return dictionary.replace(in: style.apply(to: text))
    }

    /// Returns the cleaned text, or `raw` whenever the model's answer can't be trusted.
    public func clean(_ raw: String, appName: String? = nil, names: [String] = []) async throws -> String {
        guard CleanupPolicy.shouldClean(raw) else { return raw }
        let container = try await loadedContainer()
        defer { scheduleUnload() }

        let prompt = CleanupPolicy.prompt(transcript: raw, appName: appName, names: names)
        let deadline = Date().addingTimeInterval(CleanupPolicy.timeLimit(for: raw))
        let output: String? = try await container.perform { context in
            let tokens = context.tokenizer.encode(text: prompt, addSpecialTokens: false)
            let limit = CleanupPolicy.maxOutputTokens
            let end = context.tokenizer.convertTokenToId("<|im_end|>")
            var result: [Int] = []
            var finished = false
            let onToken: (Int) -> GenerateDisposition = { token in
                if token == end { finished = true; return .stop }
                result.append(token)
                return Date() > deadline || Task.isCancelled ? .stop : .more
            }
            let info: GenerateCompletionInfo = try generate(
                input: LMInput(tokens: MLXArray(tokens)),
                parameters: GenerateParameters(maxTokens: limit, temperature: 0),
                context: context, didGenerate: onToken)
            if case .stop = info.stopReason, Date() <= deadline, result.count < limit { finished = true }
            return finished ? context.tokenizer.decode(tokenIds: result, skipSpecialTokens: true) : nil
        }
        try Task.checkCancellation()
        return CleanupPolicy.accept(output, raw: raw)
    }

    private func loadedContainer() async throws -> ModelContainer {
        idleTimer?.cancel()
        if let container { return container }
        if let loading { return try await loading.value }
        let task = Task {
            MLX.Memory.cacheLimit = 64 * 1024 * 1024
            let container = try await LLMModelFactory.shared.loadContainer(
                from: Paths.cleanupModel, using: LocalTokenizerLoader())
            // One short cleanup compiles the GPU kernels, so the first real one is fast.
            let prompt = CleanupPolicy.prompt(transcript: "Um, this is a, uh, warm up.", appName: nil)
            try await container.perform { context in
                let tokens = context.tokenizer.encode(text: prompt, addSpecialTokens: false)
                let onToken: (Int) -> GenerateDisposition = { _ in .more }
                let _: GenerateCompletionInfo = try generate(
                    input: LMInput(tokens: MLXArray(tokens)),
                    parameters: GenerateParameters(maxTokens: 8, temperature: 0),
                    context: context, didGenerate: onToken)
            }
            return container
        }
        loading = task
        defer { loading = nil }
        let result = try await task.value
        container = result
        return result
    }

    private func scheduleUnload() {
        idleTimer?.cancel()
        idleTimer = Task { [idleSeconds] in
            try? await Task.sleep(for: .seconds(idleSeconds))
            if !Task.isCancelled { self.unload() }
        }
    }
}

struct LocalTokenizerLoader: MLXLMCommon.TokenizerLoader {
    func load(from directory: URL) async throws -> any MLXLMCommon.Tokenizer {
        Bridge(upstream: try await AutoTokenizer.from(modelFolder: directory))
    }

    private struct Bridge: MLXLMCommon.Tokenizer {
        let upstream: any Tokenizers.Tokenizer
        func encode(text: String, addSpecialTokens: Bool) -> [Int] {
            upstream.encode(text: text, addSpecialTokens: addSpecialTokens)
        }
        func decode(tokenIds: [Int], skipSpecialTokens: Bool) -> String {
            upstream.decode(tokens: tokenIds, skipSpecialTokens: skipSpecialTokens)
        }
        func convertTokenToId(_ token: String) -> Int? { upstream.convertTokenToId(token) }
        func convertIdToToken(_ id: Int) -> String? { upstream.convertIdToToken(id) }
        var bosToken: String? { upstream.bosToken }
        var eosToken: String? { upstream.eosToken }
        var unknownToken: String? { upstream.unknownToken }
        func applyChatTemplate(
            messages: [[String: any Sendable]], tools: [[String: any Sendable]]?,
            additionalContext: [String: any Sendable]?
        ) throws -> [Int] {
            try upstream.applyChatTemplate(messages: messages, tools: tools, additionalContext: additionalContext)
        }
    }
}

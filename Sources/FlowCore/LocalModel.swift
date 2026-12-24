import Foundation
import MLX
import MLXLLM
import MLXLMCommon
import Tokenizers

/// A language model on the GPU. Loads on demand and frees its memory after `idleSeconds` without use.
actor LocalModel {
    enum Prompt: Sendable {
        /// Asks for `text` back with small changes, already written the way the model expects it.
        /// Every prompt starts with the same `opening`.
        case rewrite(_ text: String, opening: String, rest: String)
        /// Written with the chat template that came with the model.
        case chat(system: String, turns: [(user: String, assistant: String)] = [], user: String)
    }

    private let folder: URL
    private let warmUp: Prompt
    private let idleSeconds: Double
    private var container: ModelContainer?
    private var loading: Task<ModelContainer, Error>?
    private var idleTimer: Task<Void, Never>?
    private var memory = PromptMemory()
    private let longestGuess: Int
    private var copying: CopyingGenerator

    init(folder: URL, warmUp: Prompt, idleSeconds: Double, longestGuess: Int = 24) {
        self.folder = folder
        self.warmUp = warmUp
        self.idleSeconds = idleSeconds
        self.longestGuess = longestGuess
        copying = CopyingGenerator(longestGuess: longestGuess)
    }

    func load() async throws {
        _ = try await loadedContainer()
        scheduleUnload()
    }

    func unload() {
        idleTimer?.cancel()
        container = nil
        memory = PromptMemory()
        copying = CopyingGenerator(longestGuess: longestGuess)
        MLX.Memory.clearCache()
    }

    /// The model's answer, or nil if it ran out of time or room before finishing.
    func answer(_ prompt: Prompt, maxTokens: Int, seconds: TimeInterval) async throws -> String? {
        let container = try await loadedContainer()
        defer { scheduleUnload() }
        let deadline = Date().addingTimeInterval(seconds)
        let output: String? = try await container.perform { [memory, copying] context in
            if case .rewrite(let text, let opening, let rest) = prompt {
                return try Self.rewrite(
                    text, opening: opening, rest: rest, maxTokens: maxTokens, copying, context,
                    shouldStop: { Date() > deadline || Task.isCancelled })
            }
            let end = context.tokenizer.convertTokenToId("<|im_end|>")
            var result: [Int] = []
            var finished = false
            let onToken: (Int) -> GenerateDisposition = { token in
                if token == end { finished = true; return .stop }
                result.append(token)
                return Date() > deadline || Task.isCancelled ? .stop : .more
            }
            let info = try memory.generate(
                try Self.tokens(prompt, context.tokenizer), maxTokens: maxTokens, context: context, onToken: onToken)
            if case .stop = info.stopReason, Date() <= deadline, result.count < maxTokens { finished = true }
            return finished ? context.tokenizer.decode(tokenIds: result, skipSpecialTokens: true) : nil
        }
        try Task.checkCancellation()
        return output
    }

    private static func rewrite(
        _ text: String, opening: String, rest: String, maxTokens: Int, _ copying: CopyingGenerator,
        _ context: ModelContext, shouldStop: () -> Bool
    ) throws -> String? {
        let tokenizer = context.tokenizer
        guard let end = tokenizer.convertTokenToId("<|im_end|>") else { return nil }
        func tokens(_ text: String) -> [Int] { tokenizer.encode(text: text, addSpecialTokens: false) }
        return try copying.generate(
            tokens(opening + rest), opening: tokens(opening), copying: tokens(text), end: end, maxTokens: maxTokens,
            context: context, shouldStop: shouldStop
        ).map { tokenizer.decode(tokenIds: $0, skipSpecialTokens: true) }
    }

    private static func tokens(_ prompt: Prompt, _ tokenizer: any MLXLMCommon.Tokenizer) throws -> [Int] {
        switch prompt {
        case .rewrite(_, let opening, let rest):
            return tokenizer.encode(text: opening + rest, addSpecialTokens: false)
        case .chat(let system, let turns, let user):
            let earlier = turns.flatMap { [["role": "user", "content": $0.user], ["role": "assistant", "content": $0.assistant]] }
            return try tokenizer.applyChatTemplate(
                messages: [["role": "system", "content": system]] + earlier + [["role": "user", "content": user]],
                tools: nil, additionalContext: ["enable_thinking": false])
        }
    }

    private func loadedContainer() async throws -> ModelContainer {
        idleTimer?.cancel()
        if let container { return container }
        if let loading { return try await loading.value }
        let task = Task { [folder, warmUp, memory, copying] in
            MLX.Memory.cacheLimit = 64 * 1024 * 1024
            let container = try await LLMModelFactory.shared.loadContainer(
                from: folder, using: LocalTokenizerLoader())
            // One short answer compiles the GPU kernels, so the first real one is fast.
            try await container.perform { context in
                if case .rewrite(let text, let opening, let rest) = warmUp {
                    _ = try Self.rewrite(
                        text, opening: opening, rest: rest, maxTokens: 24, copying, context, shouldStop: { false })
                    return
                }
                _ = try memory.generate(
                    try Self.tokens(warmUp, context.tokenizer), maxTokens: 8, context: context, onToken: { _ in .more })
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

/// Remembers the last prompt, so the instructions and examples every prompt starts with are read only
/// once. Some models can't go back to an earlier point; those read each prompt from the start.
/// Only used inside `ModelContainer.perform`, which runs one prompt at a time.
private final class PromptMemory: @unchecked Sendable {
    private var tokens: [Int] = []
    private var cache: [any KVCache] = []

    func generate(
        _ prompt: [Int], maxTokens: Int, context: ModelContext, onToken: (Int) -> GenerateDisposition
    ) throws -> GenerateCompletionInfo {
        let parameters = GenerateParameters(maxTokens: maxTokens, temperature: 0)
        // At least one token must be left to read.
        let known = min(zip(tokens, prompt).prefix { $0 == $1 }.count, prompt.count - 1)
        for layer in cache where layer.isTrimmable { layer.trim(max(0, layer.offset - known)) }
        let canContinue = !cache.isEmpty && cache.allSatisfy { $0.isTrimmable && $0.offset == known }
        if !canContinue { cache = try context.model.newCache(parameters: parameters) }
        tokens = prompt
        let input = LMInput(tokens: MLXArray(Array(prompt[(canContinue ? known : 0)...])))
        let iterator = try TokenIterator(input: input, model: context.model, cache: cache, parameters: parameters)
        return MLXLMCommon.generate(input: input, context: context, iterator: iterator, didGenerate: onToken)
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

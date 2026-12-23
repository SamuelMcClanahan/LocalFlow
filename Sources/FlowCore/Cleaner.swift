import Foundation

/// Transcript cleanup with a small fine-tuned language model.
public actor Cleaner {
    private let model: LocalModel

    public init(idleSeconds: Double = 300) {
        model = LocalModel(
            folder: Paths.cleanupModel,
            warmUp: .exact(CleanupPolicy.prompt(transcript: "Um, this is a, uh, warm up.", appName: nil)),
            idleSeconds: idleSeconds)
    }

    public func load() async throws { try await model.load() }
    public func unload() async { await model.unload() }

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
        let output = try await model.answer(
            .exact(CleanupPolicy.prompt(transcript: raw, appName: appName, names: names)),
            maxTokens: CleanupPolicy.maxOutputTokens, seconds: CleanupPolicy.timeLimit(for: raw))
        return CleanupPolicy.accept(output, raw: raw)
    }
}

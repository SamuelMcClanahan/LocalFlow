import Foundation

/// Command Mode: changes a piece of text the way you say, with an instruction-following language model.
public actor Editor {
    public enum Failure: LocalizedError {
        case tooLong
        case noAnswer

        public var errorDescription: String? {
            switch self {
            case .tooLong: "Select less text, up to \(EditPolicy.maxWords) words or \(EditPolicy.maxCharacters.formatted()) characters"
            case .noAnswer: "That edit didn't work. Your text is unchanged"
            }
        }
    }

    private let model: LocalModel

    /// `folder` tries another model than the one LocalFlow downloads. This model is the largest, so it
    /// leaves memory sooner than the cleanup model. It loads again while you speak.
    public init(folder: URL? = nil, idleSeconds: Double = 120) {
        model = LocalModel(
            folder: folder ?? Paths.editingModel,
            warmUp: EditPolicy.prompt(text: "See you at noon.", command: "Make this shorter."),
            idleSeconds: idleSeconds)
    }

    public func load() async throws { try await model.load() }
    public func unload() async { await model.unload() }

    /// The edited text. Throws whenever the model's answer can't be used, so the original stays.
    public func edit(_ text: String, command: String) async throws -> String {
        guard EditPolicy.fits(text) else { throw Failure.tooLong }
        let command = Names(PersonalDictionary.load().names).spell(command)
        let output = try await model.answer(
            EditPolicy.prompt(text: text, command: command),
            maxTokens: EditPolicy.maxOutputTokens, seconds: EditPolicy.timeLimit(for: text))
        guard let edited = EditPolicy.accept(output, original: text) else { throw Failure.noAnswer }
        return edited
    }
}

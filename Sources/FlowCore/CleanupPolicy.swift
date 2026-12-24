import Foundation

public enum CleanupPolicy {
    static let maxOutputTokens = 1_024

    /// Verbatim from the model card: the model was trained on exactly this text.
    static let instructions = """
        Clean up speech-to-text transcription. Only make changes when there is a clear error. If the text is already correct, output it exactly as-is.

        The user input may include an <APP-CONTEXT> section with focused app, document, URL, selected text, or OCR screen text. Use it only to resolve obvious transcription errors, names, acronyms, and formatting intent. Never copy app context into the output unless the user dictated it.

        You may: fix obvious misspellings, remove filler words (um, uh, like), apply 'scratch that' deletions, and format numbered or bullet lists when dictated.

        Do not: paraphrase, reword, add words, remove meaningful words, change the meaning in any way, wrap the output in markdown, code fences, tags, labels, or commentary, or repeat the output more than once. Preserve the speaker's original phrasing.
        """

    static func prompt(transcript: String, appName: String?, names: [String] = []) -> LocalModel.Prompt {
        var lines: [String] = []
        if let appName, !appName.isEmpty { lines.append("App: \(appName)") }
        // The model was trained to take the spelling of names from text on the screen.
        if !names.isEmpty { lines.append("OCR screen text: \(names.joined(separator: " "))") }
        let context = lines.isEmpty
            ? "" : "<APP-CONTEXT>\n\(lines.joined(separator: "\n").prefix(1_200))\n</APP-CONTEXT>\n\n"
        // Dictated text must not be able to open or close a chat turn.
        let safe = transcript.replacingOccurrences(of: "<|", with: "< |")
        return .rewrite(
            safe, opening: "<|im_start|>user\n\(instructions)\n\n",
            rest: "\(context)\(safe)<|im_end|>\n<|im_start|>assistant\n<think>\n\n</think>\n\n")
    }

    static func wordCount(_ text: String) -> Int {
        text.split(whereSeparator: \.isWhitespace).count
    }

    /// One or two words have nothing to clean. Very long text would hit the output limit.
    static func shouldClean(_ raw: String) -> Bool {
        (3...650).contains(wordCount(raw))
    }

    static func timeLimit(for raw: String) -> TimeInterval {
        4 + Double(wordCount(raw)) * 0.04
    }

    static func accept(_ output: String?, raw: String) -> String {
        guard let text = output?.trimmingCharacters(in: .whitespacesAndNewlines),
            !text.isEmpty, text.count <= raw.count * 3
        else { return raw }
        return text
    }
}

import Foundation

/// Replacement rules, one per line: `heard text => Written Text`. A line with a single
/// term fixes only its capitalization. Lines starting with `#` are comments.
public struct PersonalDictionary: Equatable {
    public struct Rule: Equatable {
        public let heard: String
        public let written: String
    }

    public let rules: [Rule]

    public init(text: String) {
        rules = text.split(whereSeparator: \.isNewline).compactMap { line in
            let line = line.trimmingCharacters(in: .whitespaces)
            guard !line.isEmpty, !line.hasPrefix("#") else { return nil }
            guard let arrow = line.range(of: "=>") else { return Rule(heard: line, written: line) }
            let heard = line[..<arrow.lowerBound].trimmingCharacters(in: .whitespaces)
            let written = line[arrow.upperBound...].trimmingCharacters(in: .whitespaces)
            return heard.isEmpty || written.isEmpty ? nil : Rule(heard: heard, written: written)
        }
    }

    public static func load() -> PersonalDictionary {
        PersonalDictionary(text: (try? String(contentsOf: Paths.dictionary, encoding: .utf8)) ?? "")
    }

    public func apply(to text: String) -> String {
        rules.reduce(text) { text, rule in
            let pattern = "(?<![\\p{L}\\p{N}])" + NSRegularExpression.escapedPattern(for: rule.heard) + "(?![\\p{L}\\p{N}])"
            guard let regex = try? NSRegularExpression(pattern: pattern, options: .caseInsensitive) else { return text }
            return regex.stringByReplacingMatches(
                in: text, range: NSRange(text.startIndex..., in: text),
                withTemplate: NSRegularExpression.escapedTemplate(for: rule.written))
        }
    }
}

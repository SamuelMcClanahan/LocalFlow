import Foundation

/// Your own words, one per line. A single term is a name to recognize and spell this way.
/// `heard text => Written Text` replaces what was heard. Lines starting with `#` are comments.
public struct PersonalDictionary: Equatable {
    public struct Rule: Equatable {
        public let heard: String
        public let written: String
    }

    public private(set) var names: [String] = []
    public private(set) var replacements: [Rule] = []

    public init(text: String) {
        for line in text.split(whereSeparator: \.isNewline) {
            let line = line.trimmingCharacters(in: .whitespaces)
            guard !line.isEmpty, !line.hasPrefix("#") else { continue }
            guard let arrow = line.range(of: "=>") else {
                names.append(line)
                continue
            }
            let heard = line[..<arrow.lowerBound].trimmingCharacters(in: .whitespaces)
            let written = line[arrow.upperBound...].trimmingCharacters(in: .whitespaces)
            if !heard.isEmpty, !written.isEmpty { replacements.append(Rule(heard: heard, written: written)) }
        }
    }

    public static func load() -> PersonalDictionary {
        PersonalDictionary(text: (try? String(contentsOf: Paths.dictionary, encoding: .utf8)) ?? "")
    }

    public func replace(in text: String) -> String {
        replacements.reduce(text) { text, rule in
            let pattern = "(?<![\\p{L}\\p{N}])" + NSRegularExpression.escapedPattern(for: rule.heard) + "(?![\\p{L}\\p{N}])"
            guard let regex = try? NSRegularExpression(pattern: pattern, options: .caseInsensitive) else { return text }
            return regex.stringByReplacingMatches(
                in: text, range: NSRange(text.startIndex..., in: text),
                withTemplate: NSRegularExpression.escapedTemplate(for: rule.written))
        }
    }
}

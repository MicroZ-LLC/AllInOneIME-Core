import Foundation

public struct CandidateLine: Equatable, Sendable {
    public var text: String
    public var isComplete: Bool

    public init(_ text: String, isComplete: Bool = true) {
        self.text = text
        self.isComplete = isComplete
    }
}

public struct Rewrite: Equatable, Sendable {
    public var style: String
    public var line: CandidateLine

    public init(style: String, line: CandidateLine) {
        self.style = style
        self.line = line
    }
}

public struct Translation: Equatable, Sendable {
    public var language: OutputLanguage
    public var line: CandidateLine

    public init(language: OutputLanguage, line: CandidateLine) {
        self.language = language
        self.line = line
    }
}

public struct ConversionResult: Equatable, Sendable {
    public var versions: [CandidateLine]
    public var translations: [Translation]
    public var rewrites: [Rewrite]

    public init(versions: [CandidateLine] = [], translations: [Translation] = [], rewrites: [Rewrite] = []) {
        self.versions = versions
        self.translations = translations
        self.rewrites = rewrites
    }

    public static let empty = ConversionResult()

    public var isEmpty: Bool { versions.isEmpty && translations.isEmpty && rewrites.isEmpty }

    public func rewrite(_ style: String) -> CandidateLine? {
        rewrites.first { $0.style == style }?.line
    }
}

public enum CandidateParser {
    enum Tag: Equatable { case version, translation(OutputLanguage), rewrite(String), ignored }

    public static func parse(
        _ raw: String, isFinal: Bool, output: OutputLanguage? = .english, translations languages: [OutputLanguage] = [],
        maxVersions: Int = 3, ofOneLine: Bool = true
    ) -> ConversionResult {
        let lines = raw.replacingOccurrences(of: "\r\n", with: "\n")
            .replacingOccurrences(of: "\r", with: "\n")
            .components(separatedBy: "\n")
        let (tagged, untagged) = read(lines, isFinal: isFinal, output: output, translations: languages, ofOneLine: ofOneLine)
        var versions: [CandidateLine] = []
        var rewrites: [Rewrite] = []
        var translations: [Translation] = []

        for (index, entry) in tagged.enumerated() {
            let isComplete = isFinal || index < tagged.count - 1
            let text = joined(entry.lines)
            guard !text.isEmpty || !isComplete else { continue }
            switch entry.tag {
            case .version:
                versions.append(CandidateLine(text, isComplete: isComplete))
            case let .translation(language):
                if !translations.contains(where: { $0.language == language }) {
                    translations.append(Translation(language: language, line: CandidateLine(text, isComplete: isComplete)))
                }
            case let .rewrite(style):
                if !rewrites.contains(where: { $0.style == style }) {
                    rewrites.append(Rewrite(style: style, line: CandidateLine(text, isComplete: isComplete)))
                }
            case .ignored:
                break
            }
        }

        if isFinal, tagged.isEmpty {
            versions = untagged.map { CandidateLine(clean($0)) }.filter { !$0.text.isEmpty }
        }

        var seen = Set<String>()
        versions = versions.filter { line in
            guard line.isComplete else { return true }
            return seen.insert(line.text.lowercased()).inserted
        }
        translations.sort { (languages.firstIndex(of: $0.language) ?? .max) < (languages.firstIndex(of: $1.language) ?? .max) }
        return ConversionResult(versions: Array(versions.prefix(maxVersions)), translations: translations, rewrites: rewrites)
    }

    private static func read(_ lines: [String], isFinal: Bool, output: OutputLanguage?, translations: [OutputLanguage], ofOneLine: Bool)
        -> (tagged: [(tag: Tag, lines: [String])], untagged: [String])
    {
        var tagged: [(tag: Tag, lines: [String])] = [], untagged: [String] = []
        for (index, raw) in lines.enumerated() {
            let trimmed = raw.trimmingCharacters(in: .whitespaces)
            let line = stripListMarker(trimmed)
            guard !line.isEmpty, !line.hasPrefix("```"), !AnswerLines.isSeparator(trimmed) else { continue }
            if let (tag, body) = splitTag(line, output: output, translations: translations) {
                tagged.append((tag, [body]))
            } else if (isFinal || index < lines.count - 1) && !(ofOneLine && isUnknownTag(line) && holdsOneText(tagged.last?.lines)) {
                if tagged.isEmpty { untagged.append(line) } else { tagged[tagged.count - 1].lines.append(trimmed) }
            }
        }
        return (tagged, untagged)
    }

    private static func holdsOneText(_ lines: [String]?) -> Bool {
        guard let lines, lines.count == 1 else { return false }
        return !lines[0].trimmingCharacters(in: .whitespaces).isEmpty
    }

    private static func isUnknownTag(_ line: String) -> Bool {
        let name = line.prefix { $0.isASCII && ($0.isUppercase || $0 == "_") }
        let next = line.dropFirst(name.count).first
        return name.count >= 4 && (next == ":" || next == "：")
    }

    static let chineseTags: Set<String> = ["ZH", "CN", "中文", "CHINESE", "ZHHANT", "ZHTW", "ZHHK", "ZHHANTTW", "ZHHANTHK"]

    static func splitTag(_ line: String, output: OutputLanguage? = .english, translations: [OutputLanguage] = []) -> (Tag, String)? {
        guard let colon = line.firstIndex(where: { $0 == ":" || $0 == "：" }) else { return nil }
        let name = line[..<colon]
            .trimmingCharacters(in: CharacterSet(charactersIn: "*_` \t"))
            .uppercased()
        var body = String(line[line.index(after: colon)...])
        while let first = body.first, "*_".contains(first) { body.removeFirst() }
        let letters = name.filter(\.isLetter)
        var tagged: OutputLanguage?
        switch name {
        case "EN", "ENGLISH", "英文": tagged = .english
        case "ZH", "CN", "中文", "CHINESE": tagged = .chinese
        default:
            tagged =
                OutputLanguage.catalog.first(where: { $0.tag == letters })
                ?? (letters == output?.tag ? output : nil) ?? translations.first(where: { $0.tag == letters })
        }
        let asked = [output].compactMap { $0 } + translations
        if Self.chineseTags.contains(letters), !(tagged.map(asked.contains) ?? false),
            let variant = asked.first(where: \.isTraditionalChinese)
        {
            tagged = variant
        }
        guard let language = tagged else {
            guard let style = RewriteStyle.forTag(name) else { return nil }
            return (.rewrite(style.name), body)
        }
        if language == output { return (.version, body) }
        return (translations.contains(language) ? .translation(language) : .ignored, body)
    }

    static func stripListMarker(_ line: String) -> String {
        var s = Substring(line)
        if let first = s.first, "-*•".contains(first), s.dropFirst().first == " " {
            s = s.dropFirst(2)
        } else {
            let digits = s.prefix(while: { $0.isASCII && $0.isNumber })
            if !digits.isEmpty, digits.count <= 2 {
                let rest = s.dropFirst(digits.count)
                if let marker = rest.first, ".)、".contains(marker) {
                    s = rest.dropFirst()
                }
            }
        }
        return s.trimmingCharacters(in: .whitespaces)
    }

    static func stripControls(_ text: String, removing: Bool = false) -> String {
        var out = String.UnicodeScalarView()
        for scalar in text.unicodeScalars {
            switch scalar.properties.generalCategory {
            case .control, .lineSeparator, .paragraphSeparator:
                if !removing { out.append(" ") }
            default:
                if (0x202A...0x202E).contains(scalar.value) || (0x2066...0x2069).contains(scalar.value) {
                    continue
                }
                if removing, [0x200E, 0x200F, 0x061C].contains(scalar.value) { continue }
                out.append(scalar)
            }
        }
        return String(out)
    }

    static func clean(_ text: String) -> String {
        unquoted(stripControls(text).trimmingCharacters(in: .whitespaces))
    }

    private static func joined(_ lines: [String]) -> String {
        let kept = lines.map { stripControls($0).trimmingCharacters(in: .whitespaces) }.filter { !$0.isEmpty }
        return unquoted(kept.joined(separator: "\n"))
    }

    private static func unquoted(_ text: String) -> String {
        var s = text
        for _ in 0..<2 {
            for (open, close) in [("\"", "\""), ("“", "”"), ("'", "'"), ("‘", "’"), ("「", "」"), ("**", "**"), ("`", "`")]
            where s.count >= open.count + close.count && s.hasPrefix(open) && s.hasSuffix(close) {
                let inner = withoutApostrophes(s.dropFirst(open.count).dropLast(close.count))
                guard !inner.contains(open), !inner.contains(close) else { continue }
                s = String(s.dropFirst(open.count).dropLast(close.count)).trimmingCharacters(in: .whitespaces)
            }
        }
        return s
    }

    private static func withoutApostrophes(_ text: Substring) -> String {
        let chars = Array(text)
        return String(
            chars.indices.compactMap { i -> Character? in
                let between = i > 0 && i < chars.count - 1 && chars[i - 1].isLetter && chars[i + 1].isLetter
                return (chars[i] == "'" || chars[i] == "’") && between ? nil : chars[i]
            })
    }
}

import Foundation

public enum WritingMode: String, Equatable, Sendable {
    case improve
    case translate
    case both

    public static func parse(_ command: Command?, _ text: String, improveTranslates: Bool = false,
                             trigger: String? = "@", other: String? = nil) -> (mode: WritingMode, text: String) {
        let own: WritingMode = command?.preset == .translate ? .translate : .improve
        return parse(command, text, improveTranslates: improveTranslates, trigger: trigger,
                     offered: other ?? (own == .translate ? Command.improve : .translate).name)
    }

    public static func parse(_ command: Command?, _ text: String, improveTranslates: Bool = false, trigger: String? = "@",
                             offered other: String?) -> (mode: WritingMode, text: String) {
        let parsed = commands(command, text, token: trigger.flatMap { trigger in other.map { trigger + $0 } })
        return (parsed.mode == .improve && improveTranslates ? .both : parsed.mode, parsed.text)
    }

    static let namesAreText = "\u{0}"

    private static func commands(_ command: Command?, _ text: String, token: String?) -> (mode: WritingMode, text: String) {
        let own: WritingMode = command?.preset == .translate ? .translate : .improve
        if text.hasPrefix(namesAreText) { return (own, String(text.dropFirst())) }
        guard let token, let name = place(of: token, in: text) else { return (own, text) }
        let before = text[..<name.lowerBound], after = text[name.upperBound...]
        let staysApart = before.last.map { !$0.isWhitespace && !($0.isWide && after.dropFirst().first?.isWide == true) } ?? false
        return (.both, (String(before) + (staysApart ? after : after.dropFirst())).trimmingCharacters(in: .whitespaces))
    }

    static func place(of name: String, in text: some StringProtocol) -> Range<String.Index>? {
        var from = text.startIndex
        while let found = text.range(of: name, options: .literal, range: from..<text.endIndex) {
            let begins = text[..<found.lowerBound].last.map(mayStandBeforeAName) ?? true
            if begins, text[found.upperBound...].first?.isWhitespace ?? true { return found }
            from = found.upperBound
        }
        return nil
    }

    static func mayStandBeforeAName(_ character: Character) -> Bool {
        !(character.isASCII && (character.isLetter || character.isNumber))
    }
}

public struct WritingPlan: Equatable, Sendable {
    public var versions: OutputLanguage?
    public var translations: [OutputLanguage]
    public var styles: [RewriteStyle]
    public var input: OutputLanguage

    public static func make(_ mode: WritingMode, text: String, config: Config) -> WritingPlan {
        make(mode, input: config.writtenLanguage(of: text), config: config)
    }

    public static func make(_ mode: WritingMode, input: OutputLanguage, config: Config) -> WritingPlan {
        let styles: [RewriteStyle] = []
        guard mode != .improve else { return WritingPlan(versions: input, translations: [], styles: styles, input: input) }
        let targets = config.outputLanguages.filter { !$0.isSame(as: input) }
        switch targets.count {
        case 0:
            return WritingPlan(versions: input, translations: [], styles: styles, input: input)
        case 1:
            return WritingPlan(versions: targets[0], translations: [], styles: styles, input: input)
        default:
            return WritingPlan(versions: nil, translations: targets, styles: styles, input: input)
        }
    }

    var lineCount: Int { (versions == nil ? 0 : 3) + translations.count + styles.count }

    var lineTags: [String] {
        (versions.map { Array(repeating: $0.tag, count: 3) } ?? []) + translations.map(\.tag) + styles.map(\.lineTag)
    }

    var key: String {
        [versions?.code ?? "-", translations.map(\.code).joined(separator: "+"), styles.map(\.tag).joined(separator: ",")]
            .joined(separator: "|")
    }
}

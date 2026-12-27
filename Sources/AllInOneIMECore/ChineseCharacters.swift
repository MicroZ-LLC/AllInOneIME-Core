import Foundation

public enum ChineseCharacters: String, Codable, CaseIterable, Sendable {
    case simplified
    case taiwan
    case hongkong

    public var isTraditional: Bool { self != .simplified }

    public static func preferred(from identifiers: [String]) -> ChineseCharacters {
        guard let tag = identifiers.lazy.map(InterfaceLanguage.Tag.init).first(where: { $0.language == "zh" }), tag.traditional
        else { return .simplified }
        return tag.region == "HK" ? .hongkong : .taiwan
    }

    public var language: OutputLanguage {
        switch self {
        case .simplified: return .chinese
        case .taiwan: return .traditionalTaiwan
        case .hongkong: return .traditionalHongKong
        }
    }

    public func name(in language: String) -> String {
        let t = InterfaceWords(language: language)
        switch self {
        case .simplified: return t.tr("简体", "Simplified")
        case .taiwan: return t.tr("繁體（台灣）", "Traditional (Taiwan)")
        case .hongkong: return t.tr("繁體（香港）", "Traditional (Hong Kong)")
        }
    }

    public static func writtenTraditional(_ text: String, chinese: ChineseCharacters = .simplified, limit: Int = 400) -> Bool? {
        let text = String(text.prefix(limit))
        guard text.containsHan, !text.unicodeScalars.contains(where: isKana) else { return nil }
        if let told = lastTold.withLock({ $0 }), told.text == text, told.chinese == chinese { return told.traditional }
        let simplified = changed(text, by: "Hans-Hant", except: chinese.simplifiedAlike)
        let traditional = changed(text, by: "Hant-Hans")
        let answer = simplified == traditional ? nil : traditional > simplified
        lastTold.withLock { $0 = (text, chinese, answer) }
        return answer
    }

    private static let lastTold = Locked<(text: String, chinese: ChineseCharacters, traditional: Bool?)?>(initialState: nil)

    var simplifiedAlike: Set<Unicode.Scalar> {
        switch self {
        case .simplified: return []
        case .taiwan: return Self.traditionalAlike
        case .hongkong: return Self.hongKongAlike
        }
    }

    private static let traditionalAlike = Set("沉喂舍挽杆彷漓礴坂吣埯岙漤鼗鿭".unicodeScalars)

    private static let hongKongAlike = traditionalAlike.union("着泄睾温户税脱悦卧葱兑囱叁愠揾氲蜕媪煴捝棁榅腽".unicodeScalars)

    private static func isKana(_ scalar: Unicode.Scalar) -> Bool {
        (0x3040...0x30FF).contains(scalar.value) || (0xFF66...0xFF9F).contains(scalar.value)
    }

    private static func changed(_ text: String, by id: String, except kept: Set<Unicode.Scalar> = []) -> Int {
        guard let other = text.applyingTransform(StringTransform(rawValue: id), reverse: false) else { return 0 }
        let (before, after) = (Array(text.unicodeScalars), Array(other.unicodeScalars))
        guard before.count == after.count else { return other == text ? 0 : before.count }
        return zip(before, after).filter { $0 != $1 && !kept.contains($0) }.count
    }

    public var openCCConfig: String? {
        switch self {
        case .simplified: return nil
        case .taiwan: return "s2twp.json"
        case .hongkong: return "s2hk.json"
        }
    }

    public static let openCCFiles = [
        "s2twp.json", "s2hk.json", "s2tw.json",
        "STPhrases.ocd2", "STCharacters.ocd2", "TWPhrases.ocd2", "TWVariants.ocd2", "HKVariants.ocd2",
        "t2tw.json", "t2hk.json", "t2s.json", "TSPhrases.ocd2", "TSCharacters.ocd2",
    ]

    public var openCCData: [String] {
        guard let config = openCCConfig else { return [] }
        let variants = self == .hongkong ? ["HKVariants.ocd2"] : ["TWPhrases.ocd2", "TWVariants.ocd2"]
        return [config, "STPhrases.ocd2", "STCharacters.ocd2"] + variants
    }

    public final class Written: Sendable {
        private let characters = Locked<ChineseCharacters?>(initialState: nil)

        public init() {}

        public func wrote(_ characters: ChineseCharacters) {
            self.characters.withLock { $0 = characters }
        }

        public func changed(_ config: Config) -> ChineseCharacters? {
            let now = config.typedChinese
            return characters.withLock { written in
                guard written != now else { return nil }
                written = now
                return now
            }
        }
    }

    static let switchName = "traditionalization"

    var fromTraditional: (option: String, openCC: String) {
        switch self {
        case .simplified: return ("zh_hans", "t2s.json")
        case .taiwan: return ("zh_hant_tw", "t2tw.json")
        case .hongkong: return ("zh_hant_hk", "t2hk.json")
        }
    }

    public func patch(schema: String) -> String? {
        var lines = ["  # \(name(in: "en")) characters: Settings → Input → Chinese → Characters."]
        if let index = Self.switchIndex(Self.switchName, inSchema: schema) {
            guard let config = openCCConfig else { return nil }
            lines += ["  switches/@\(index)/reset: 1", "  traditionalize/opencc_config: \(config)"]
        } else {
            guard let converted = fromTraditionalLines(schema: schema) else { return nil }
            lines += converted
            if !isTraditional { return lines.joined(separator: "\n") + "\n" }
        }
        return (lines + Self.quotationMarks).joined(separator: "\n") + "\n"
    }

    static let simplificationName = "simplification"

    private func fromTraditionalLines(schema: String) -> [String]? {
        let (option, config) = fromTraditional
        if let (index, options) = Self.optionSwitch(with: option, inSchema: schema), let reset = options.firstIndex(of: option) {
            return ["  switches/@\(index)/reset: \(reset)", "  \(option)/opencc_config: \(config)"]
        }
        guard let index = Self.switchIndex(Self.simplificationName, inSchema: schema) else { return nil }
        return ["  switches/@\(index)/reset: 1", "  simplifier/opencc_config: \(config)"]
    }

    public var addedSwitchPatch: String? {
        guard let config = openCCConfig else { return nil }
        return
            ([
                "  # \(name(in: "en")) characters: Settings → Input → Chinese → Characters. rime-ice's switch, added.",
                "  switches/@next: { name: \(Self.switchName), reset: 1, states: [ 简, 繁 ] }",
                "  traditionalize: { option_name: \(Self.switchName), opencc_config: \(config), tips: none, tags: [ abc ] }",
                "  \"engine/filters/@before 0\": simplifier@traditionalize",
            ] + Self.quotationMarks).joined(separator: "\n") + "\n"
    }

    private static let quotationMarks = ["half_shape", "full_shape"].flatMap { shape in
        ["  \"punctuator/\(shape)/\\\"\": { pair: [ \"「\", \"」\" ] }", "  \"punctuator/\(shape)/'\": { pair: [ \"『\", \"』\" ] }"]
    }

    static func optionSwitch(with option: String, inSchema text: String) -> (index: Int, options: [String])? {
        var inSwitches = false, itemIndent: Int?, index = -1
        var options: [String] = [], listIndent: Int?
        for line in text.split(separator: "\n", omittingEmptySubsequences: false) {
            let indent = line.prefix(while: { $0 == " " }).count
            var content = line.trimmingCharacters(in: .whitespaces)
            if content.isEmpty || content.hasPrefix("#") { continue }
            if let comment = content.range(of: " #") { content = String(content[..<comment.lowerBound]) }
            let item = content.hasPrefix("- ") && indent == (itemIndent ?? indent)
            if indent == 0, !(inSwitches && item) {
                if inSwitches, options.contains(option) { return (index, options) }
                inSwitches = content.hasPrefix("switches:")
                continue
            }
            guard inSwitches else { continue }
            if let at = listIndent, indent >= at, !item, content.hasPrefix("- ") {
                options.append(content.dropFirst(2).trimmingCharacters(in: .whitespaces))
                continue
            }
            listIndent = nil
            var key = content, keyIndent = indent
            if item {
                if options.contains(option) { return (index, options) }
                itemIndent = indent
                index += 1
                options = []
                key = content.dropFirst(2).trimmingCharacters(in: .whitespaces)
                keyIndent = indent + 2
            }
            guard key.hasPrefix("options:") else { continue }
            let rest = key.dropFirst("options:".count).trimmingCharacters(in: .whitespaces)
            if rest.hasPrefix("[") {
                options = rest.trimmingCharacters(in: CharacterSet(charactersIn: "[] ")).split(separator: ",")
                    .map { $0.trimmingCharacters(in: .whitespaces) }
            } else {
                listIndent = keyIndent
            }
        }
        return inSwitches && options.contains(option) ? (index, options) : nil
    }

    static func switchIndex(_ name: String, inSchema text: String) -> Int? {
        var inSwitches = false, index = -1
        for line in text.split(separator: "\n", omittingEmptySubsequences: false) {
            let indent = line.prefix(while: { $0 == " " }).count
            var content = line.trimmingCharacters(in: .whitespaces)
            if content.isEmpty || content.hasPrefix("#") { continue }
            if indent == 0, !(inSwitches && content.hasPrefix("- ")) {
                inSwitches = content.hasPrefix("switches:")
                continue
            }
            guard inSwitches else { continue }
            if content.hasPrefix("- ") {
                index += 1
                content = String(content.dropFirst(2))
            }
            if let comment = content.range(of: " #") { content = String(content[..<comment.lowerBound]) }
            guard index >= 0, let found = content.range(of: #"(?:^|[{,]\s*)name:\s*([A-Za-z0-9_]+)"#, options: .regularExpression)
            else { continue }
            let value = content[found].split(separator: ":").last?.trimmingCharacters(in: .whitespaces)
            if value == name { return index }
        }
        return nil
    }
}

extension OutputLanguage {
    public static let traditionalTaiwan = OutputLanguage("zh-Hant-TW")
    public static let traditionalHongKong = OutputLanguage("zh-Hant-HK")

    public init(_ language: Language, chinese: ChineseCharacters) {
        self = language == .chinese ? chinese.language : OutputLanguage(language)
    }

    public var isChinese: Bool { InterfaceLanguage.isChinese(code) }

    public var isTraditionalChinese: Bool {
        let tag = InterfaceLanguage.Tag(code)
        return tag.language == "zh" && tag.traditional
    }

    public func isSame(as other: OutputLanguage) -> Bool {
        if self == other { return true }
        let tag = InterfaceLanguage.Tag(code)
        guard tag.language == "zh" else { return false }
        let otherTag = InterfaceLanguage.Tag(other.code)
        return otherTag.language == "zh" && tag.traditional == otherTag.traditional
    }

    public static func of(_ text: String, language: Language, chinese: ChineseCharacters) -> OutputLanguage {
        if Language.isJapanese(text) { return .japanese }
        guard language == .chinese, let traditional = ChineseCharacters.writtenTraditional(text, chinese: chinese) else {
            return OutputLanguage(language, chinese: chinese)
        }
        if !traditional { return .chinese }
        return chinese.isTraditional ? chinese.language : OutputLanguage("zh-Hant")
    }

    func written(_ text: String) -> String {
        guard isTraditionalChinese, text.containsHan else { return text }
        if self == .traditionalTaiwan, let taiwan = Prompt.taiwan[text] { return taiwan }
        return text.applyingTransform(StringTransform(rawValue: "Hans-Hant"), reverse: false) ?? text
    }
}

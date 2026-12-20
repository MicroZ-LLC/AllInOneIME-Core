import Foundation

public enum Language: String, Codable, CaseIterable, Sendable {
    case chinese = "zh"
    case english = "en"
    case french = "fr"
    case korean = "ko"
    case hindi = "hi"

    public var displayName: String {
        switch self {
        case .chinese: return "中文"
        case .english: return "英文"
        case .french: return "法语"
        case .korean: return "韩语"
        case .hindi: return "印地语"
        }
    }

    public var englishName: String {
        switch self {
        case .chinese: return "Chinese"
        case .english: return "English"
        case .french: return "French"
        case .korean: return "Korean"
        case .hindi: return "Hindi"
        }
    }

    public func name(in language: String) -> String {
        if InterfaceLanguage.isSimplifiedChinese(language) { return displayName }
        if language == "en" { return englishName }
        return Locale(identifier: language).localizedString(forLanguageCode: rawValue) ?? englishName
    }

    var tag: String { rawValue.uppercased() }

    var promptName: String { self == .chinese ? "Simplified Chinese" : englishName }

    public var isLatin: Bool { self == .english || self == .french }

    public var defaultKeyboardLayout: String? { self == .french ? "com.apple.keylayout.French" : nil }

    public static func of(_ text: String, french: Bool = false) -> Language {
        if text.containsHan { return .chinese }
        let scalars = text.unicodeScalars
        if scalars.contains(where: { (0xAC00...0xD7A3).contains($0.value) || (0x3131...0x318E).contains($0.value) }) { return .korean }
        if scalars.contains(where: { (0x0900...0x097F).contains($0.value) }) { return .hindi }
        guard french else { return .english }
        return Platform.current.languages.dominantLanguage(of: text, among: ["en", "fr"])?.code == "fr" ? .french : .english
    }

    public static func isJapanese(_ text: String) -> Bool {
        text.unicodeScalars.contains { isKana($0.value) }
    }

    static func isKana(_ v: UInt32) -> Bool {
        (0x3041...0x3096).contains(v) || (0x309D...0x309F).contains(v) || (0x30A1...0x30FA).contains(v)
            || (0x30FD...0x30FF).contains(v) || (0x31F0...0x31FF).contains(v) || (0xFF66...0xFF9D).contains(v)
    }
}

public struct OutputLanguage: Hashable, Codable, Sendable, Identifiable {
    public let code: String

    public init(_ code: String) { self.code = code }

    public init(_ language: Language) { code = language.rawValue }

    public var id: String { code }

    public static let english = OutputLanguage("en")
    public static let chinese = OutputLanguage("zh")
    public static let japanese = OutputLanguage("ja")

    public static let catalog: [OutputLanguage] = [
        "en", "zh", "zh-Hant", "ja", "ko", "fr", "de", "es", "pt", "it", "ru", "vi", "th", "id", "ar",
        "hi", "bn", "te", "mr", "ta", "gu", "kn", "ml", "pa", "ur",
    ].map(OutputLanguage.init)

    static let indian: [String: (english: String, chinese: String, script: String)] = [
        "hi": ("Hindi", "印地语", "Devanagari"),
        "bn": ("Bengali", "孟加拉语", "Bengali"),
        "te": ("Telugu", "泰卢固语", "Telugu"),
        "mr": ("Marathi", "马拉地语", "Devanagari"),
        "ta": ("Tamil", "泰米尔语", "Tamil"),
        "gu": ("Gujarati", "古吉拉特语", "Gujarati"),
        "kn": ("Kannada", "卡纳达语", "Kannada"),
        "ml": ("Malayalam", "马拉雅拉姆语", "Malayalam"),
        "pa": ("Punjabi", "旁遮普语", "Gurmukhi"),
        "ur": ("Urdu", "乌尔都语", "Urdu (Perso-Arabic)"),
    ]

    var script: String? { Self.indian[code]?.script }

    public static func preferred(from identifiers: [String]) -> OutputLanguage? {
        for identifier in identifiers {
            let parts = identifier.replacingOccurrences(of: "_", with: "-").split(separator: "-").map(String.init)
            guard let code = parts.first?.lowercased(), code != "en" else { continue }
            var candidate = code
            if code == "zh" {
                let traditional = parts.dropFirst().contains { ["hant", "tw", "hk", "mo"].contains($0.lowercased()) }
                candidate = traditional ? "zh-Hant" : "zh"
            }
            if let language = catalog.first(where: { $0.code == candidate }) { return language }
        }
        return nil
    }

    public var input: Language? { Language(rawValue: code) }

    var tag: String { code.uppercased().filter(\.isLetter) }

    var promptName: String {
        switch code {
        case "zh": return "Simplified Chinese"
        case "zh-Hant": return "Traditional Chinese"
        case "zh-Hant-TW": return "Traditional Chinese (Taiwan)"
        case "zh-Hant-HK": return "Traditional Chinese (Hong Kong)"
        default:
            if let indian = Self.indian[code] { return "\(indian.english) (\(indian.script) script)" }
            return Locale(identifier: "en").localizedString(forIdentifier: code) ?? code
        }
    }

    public func name(chinese: Bool) -> String { name(in: InterfaceLanguage.code(chinese: chinese)) }

    public func name(in language: String) -> String {
        if InterfaceLanguage.isSimplifiedChinese(language) {
            switch code {
            case "en": return "英文"
            case "zh": return "中文"
            case "ja": return "日语"
            case "zh-Hant": return "繁体中文"
            case "zh-Hant-TW": return "繁体中文（台湾）"
            case "zh-Hant-HK": return "繁体中文（香港）"
            default: if let indian = Self.indian[code] { return indian.chinese }
            }
        } else if language == "en" {
            switch code {
            case "zh": return "Chinese"
            case "ja": return "Japanese"
            case "zh-Hant": return "Traditional Chinese"
            case "zh-Hant-TW": return "Traditional Chinese (Taiwan)"
            case "zh-Hant-HK": return "Traditional Chinese (Hong Kong)"
            default: if let indian = Self.indian[code] { return indian.english }
            }
        }
        return Locale(identifier: language).localizedString(forIdentifier: code) ?? code
    }

    public func name(in language: String, typing chinese: ChineseCharacters) -> String {
        guard code == "zh", chinese.isTraditional else { return name(in: language) }
        if InterfaceLanguage.isSimplifiedChinese(language) { return "简体中文" }
        if language == "en" { return "Simplified Chinese" }
        return Locale(identifier: language).localizedString(forIdentifier: "zh-Hans") ?? name(in: language)
    }

    public init(from decoder: Decoder) throws {
        code = try decoder.singleValueContainer().decode(String.self)
    }

    public func encode(to encoder: Encoder) throws {
        var c = encoder.singleValueContainer()
        try c.encode(code)
    }
}

extension Language {
    public func matches(_ output: OutputLanguage, chinese: ChineseCharacters = .simplified) -> Bool {
        self == .chinese ? chinese.language.isSame(as: output) : output.input == self
    }
}

public enum Input: Hashable, Sendable {
    case language(Language)
    case code

    public var rawValue: String {
        switch self {
        case let .language(language): return language.rawValue
        case .code: return Self.codeValue
        }
    }

    public init?(rawValue: String) {
        if rawValue == Self.codeValue {
            self = .code
        } else if let language = Language(rawValue: rawValue) {
            self = .language(language)
        } else {
            return nil
        }
    }

    public static let codeValue = "code"

    public var language: Language? {
        if case let .language(language) = self { return language }
        return nil
    }
}

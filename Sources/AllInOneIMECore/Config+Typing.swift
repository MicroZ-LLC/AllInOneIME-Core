import Foundation

public extension Config {
    var typedChinese: ChineseCharacters {
        chineseCharacters ?? .preferred(from: Platform.current.userLanguages.preferred)
    }

    var typedPinyin: PinyinScheme { PinyinScheme(setting: pinyinScheme) }

    func typedLanguage(_ language: Language) -> OutputLanguage { OutputLanguage(language, chinese: typedChinese) }

    func writtenLanguage(of text: String) -> OutputLanguage {
        let language = language(of: text)
        if language == .chinese, readsKanjiAsJapanese, KanjiText.fitsJapanese(text) { return .japanese }
        return OutputLanguage.of(text, language: language, chinese: typedChinese)
    }

    var readsKanjiAsJapanese: Bool {
        guard !inputLanguages.contains(.chinese) else { return false }
        func isJapanese(_ code: String) -> Bool { InterfaceLanguage.Tag(code).language == "ja" }
        if let uiLanguage, isJapanese(uiLanguage) { return true }
        guard uiLanguage.map({ InterfaceLanguage.Tag($0).language != "zh" }) ?? true else { return false }
        return Platform.current.userLanguages.preferred.first.map(isJapanese) ?? false
    }

    var typedShapeCode: ShapeCode? { ShapeCode(setting: shapeCode) }
}

extension Config {
    static func decodeTyping(_ c: KeyedDecodingContainer<CodingKeys>, _ decoder: Decoder) -> (String?, String?, Set<Trial>) {
        func string(_ key: CodingKeys) -> String? { (try? c.decodeIfPresent(String.self, forKey: key)).flatMap { $0 } }
        return (
            PinyinScheme(setting: string(.pinyinScheme)).setting, ShapeCode(setting: string(.shapeCode))?.rawValue,
            Trial.read(from: decoder)
        )
    }

    func encodeTyping(into c: inout KeyedEncodingContainer<CodingKeys>, _ encoder: Encoder) throws {
        try c.encodeIfPresent(typedPinyin.setting, forKey: .pinyinScheme)
        try c.encodeIfPresent(typedShapeCode?.rawValue, forKey: .shapeCode)
        try Trial.write(trials, to: encoder)
    }
}

public extension Config {
    static var allKeys: [String] { CodingKeys.allCases.map(\.rawValue) + [Trial.FileKey.trials.rawValue] }

    static let retiredKeys = ["voiceInput", "questionRounds"]
}

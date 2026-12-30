import Foundation

public final class SelectionConverter {
    private let makeEngine: () -> PinyinEngine?
    private let isValid: (PinyinEngine) -> Bool
    private let dictionary: () -> EnglishDictionary?
    private var engine: PinyinEngine?

    public init(
        makeEngine: @escaping () -> PinyinEngine?, isValid: @escaping (PinyinEngine) -> Bool = { _ in true },
        dictionary: @escaping () -> EnglishDictionary? = { nil }
    ) {
        self.makeEngine = makeEngine
        self.isValid = isValid
        self.dictionary = dictionary
    }

    public func chinese(for selected: String, config: Config) -> String? {
        guard config.inputLanguages.contains(.chinese), config.typedPinyin == .full,
            let selection = PinyinSelection(selected, isEnglish: isEnglish(config)), let engine = readyEngine()
        else { return nil }
        return Self.convert(selection, with: engine, removed: config.removedCandidates)
    }

    public func chinese(typed: TypedPinyin, config: Config) -> (letters: String, chinese: String)? {
        guard let letters = typed.pinyin(isEnglish: isEnglish(config)), let chinese = chinese(for: letters, config: config) else {
            return nil
        }
        return (letters, chinese)
    }

    private func isEnglish(_ config: Config) -> (String) -> Bool {
        lazy var known = Set((config.englishWords + EnglishWords.curated).map(EnglishWords.key))
        lazy var words = dictionary()
        return { PinyinSelection.isEnglish($0, dictionary: words, known: known) }
    }

    private func readyEngine() -> PinyinEngine? {
        if let engine, isValid(engine) { return engine }
        engine = makeEngine()
        return engine
    }

    private static func convert(_ selection: PinyinSelection, with engine: PinyinEngine, removed: [String]) -> String? {
        _ = engine.selectSchema(PinyinScheme.full.schema)
        engine.setAsciiMode(false)
        engine.setRemovedCandidates(removed)
        engine.clearComposition()
        engine.type(selection.typed)
        let found = engine.snapshot().candidates.first { selection.accepts($0.text) }?.text
        engine.clearComposition()
        _ = engine.takeCommit()
        return found
    }
}

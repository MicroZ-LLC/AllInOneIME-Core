import Foundation

public final class SelectionConverter {
    private let makeEngine: () -> PinyinEngine?
    private let isValid: (PinyinEngine) -> Bool
    private let dictionary: () -> EnglishDictionary?
    private var engine: PinyinEngine?

    public init(makeEngine: @escaping () -> PinyinEngine?, isValid: @escaping (PinyinEngine) -> Bool = { _ in true },
                dictionary: @escaping () -> EnglishDictionary? = { nil }) {
        self.makeEngine = makeEngine
        self.isValid = isValid
        self.dictionary = dictionary
    }

    public func chinese(for selected: String, config: Config) -> String? {
        guard config.inputLanguages.contains(.chinese), config.typedPinyin == .full else { return nil }
        let known = { Set((config.englishWords + EnglishWords.curated).map(EnglishWords.key)) }
        let isEnglish = { PinyinSelection.isEnglish($0, dictionary: self.dictionary(), known: known()) }
        guard let selection = PinyinSelection(selected, isEnglish: isEnglish), let engine = readyEngine() else { return nil }
        return Self.convert(selection, with: engine, removed: config.removedCandidates)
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
        for letter in selection.typed.utf8 { _ = engine.processKey(Int32(letter), mask: 0) }
        let found = engine.snapshot().candidates.first { selection.accepts($0.text) }?.text
        engine.clearComposition()
        _ = engine.takeCommit()
        return found
    }
}

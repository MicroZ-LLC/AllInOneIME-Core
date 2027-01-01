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
        let isEnglish = isEnglish(config)
        if let mixed = typed.mixed(isEnglish: isEnglish), let chinese = chinese(for: mixed, config: config) {
            return (mixed.letters, chinese)
        }
        guard let letters = typed.pinyin(isEnglish: isEnglish), let chinese = chinese(for: letters, config: config) else {
            return nil
        }
        return (letters, chinese)
    }

    private func chinese(for mixed: MixedPinyin, config: Config) -> String? {
        guard config.inputLanguages.contains(.chinese), config.typedPinyin == .full, let engine = readyEngine() else { return nil }
        return mixed.written { run in
            PinyinSelection(run: run).flatMap { Self.convert($0, with: engine, removed: config.removedCandidates) }
        }
    }

    private func isEnglish(_ config: Config) -> (String) -> Bool {
        lazy var known = Set((config.englishWords + EnglishWords.curated).map(EnglishWords.key))
        lazy var words = dictionary()
        return { PinyinSelection.isEnglish($0, dictionary: words, known: known) }
    }

    public func homophones(of word: String, near: Bool, config: Config) -> [Homophone] {
        guard config.inputLanguages.contains(.chinese), config.typedPinyin == .full else { return [] }
        let spellings = HanReadings.spellings(of: word)
        guard !spellings.isEmpty, let engine = readyEngine() else { return [] }
        let read = spellings.map { ($0, Self.candidates($0, with: engine, removed: config.removedCandidates)) }
        let known = read.filter { $0.1.contains(word) }, unknown = read.filter { !$0.1.contains(word) }
        var lists = (known + unknown).map { spelling, texts in
            texts.filter { $0 != word }.map { Homophone(text: $0, spelling: spelling) }
        }
        var found = Self.interleaved(lists)
        if near {
            lists = spellings.flatMap(HanReadings.near).map { spelling in
                Self.candidates(spelling, with: engine, removed: config.removedCandidates).map { Homophone(text: $0, spelling: spelling) }
            }
            found += Self.interleaved(lists)
        }
        var seen: Set<String> = [word]
        return found.filter { seen.insert($0.text).inserted }
    }

    public func learn(_ picked: [Homophone], config: Config) {
        guard config.inputLanguages.contains(.chinese), config.typedPinyin == .full, let engine = readyEngine() else { return }
        for word in picked {
            Self.begin(word.spelling, with: engine, removed: config.removedCandidates)
            var rest = word.text[...]
            while !rest.isEmpty, let picked = Self.pickPrefix(of: rest, with: engine) { rest = rest.dropFirst(picked) }
            engine.clearComposition()
            _ = engine.takeCommit()
        }
    }

    private static let pagesOfWords = 3
    private static let pagesOfCharacters = 8
    private static let pagesLearnedFrom = 20

    private static func pickPrefix(of text: Substring, with engine: PinyinEngine) -> Int? {
        var best: (page: Int, index: Int, length: Int)?
        for number in 0..<pagesLearnedFrom {
            guard let page = number == 0 ? engine.snapshot() : engine.candidatePage(number), !page.candidates.isEmpty else { break }
            for (index, candidate) in page.candidates.enumerated() where text.hasPrefix(candidate.text) && !candidate.text.isEmpty {
                if candidate.text.count > best?.length ?? 0 { best = (number, index, candidate.text.count) }
            }
            if best?.length == text.count { break }
        }
        guard let best else { return nil }
        for _ in 0..<best.page { _ = engine.processKey(RimeKey.pageDown, mask: 0) }
        return engine.selectCandidate(onPage: best.index) ? best.length : nil
    }

    private static func interleaved(_ lists: [[Homophone]]) -> [Homophone] {
        (0..<(lists.map(\.count).max() ?? 0)).flatMap { place in lists.compactMap { $0.indices.contains(place) ? $0[place] : nil } }
    }

    private static func begin(_ spelling: [String], with engine: PinyinEngine, removed: [String]) {
        _ = engine.selectSchema(PinyinScheme.full.schema)
        engine.setAsciiMode(false)
        engine.setRemovedCandidates(removed)
        engine.clearComposition()
        engine.type(spelling.joined(separator: "'"))
    }

    private static func candidates(_ spelling: [String], with engine: PinyinEngine, removed: [String]) -> [String] {
        begin(spelling, with: engine, removed: removed)
        var found: [String] = []
        for number in 0..<(spelling.count == 1 ? pagesOfCharacters : pagesOfWords) {
            guard let page = number == 0 ? engine.snapshot() : engine.candidatePage(number), !page.candidates.isEmpty else { break }
            found += page.candidates.map(\.text)
        }
        engine.clearComposition()
        _ = engine.takeCommit()
        return found.filter { HanSelection.isHan($0) && HanReadings.fits($0, spelling) }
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

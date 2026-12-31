import Foundation

public struct LettersRemembered {
    let learned: LearnedStore
    let config: () -> Config?
    let noted: (_ letters: Int) -> Void

    public init(learned: LearnedStore, config: @escaping () -> Config?, noted: @escaping (_ letters: Int) -> Void = { _ in }) {
        self.learned = learned
        self.config = config
        self.noted = noted
    }

    public func follow(_ engine: EnglishWordsEngine, typed: @escaping (String) -> Void) {
        engine.rawCommitted = { [weak engine] letters in
            guard let engine else { return }
            if !EnglishWords.isAbbreviation(letters, scheme: engine.scheme) { typed(letters) }
            followed(by: letters, letters: letters, in: engine)
        }
        engine.otherPicked = { [weak engine] text, letters in
            guard let engine else { return }
            followed(by: text, letters: letters, in: engine)
        }
        engine.lettersAsTyped = { [weak engine] letters in engine.flatMap { offered(letters, in: $0) } }
        engine.isOfferedAsLetters = { [weak engine] text in engine.map { isOffered(text, in: $0) } == true }
    }

    public func removed(_ text: String, in engine: EnglishWordsEngine?) -> Bool {
        defer { engine?.lettersPlaced = nil }
        if let engine, isOffered(text, in: engine) {
            learned.neverOffer(text)
            return true
        }
        if EnglishWords.key(text) == text.lowercased() { learned.forgetLetters(text) }
        return false
    }

    private func isOffered(_ text: String, in engine: EnglishWordsEngine) -> Bool {
        guard let placed = engine.lettersPlaced, placed.typed == EnglishWords.key(text) else { return false }
        return engine.rawInput == text && !engine.words.contains(text) && (placed.place != nil || learned.asTyped(text) != nil)
    }

    private func offered(_ letters: String, in engine: EnglishWordsEngine) -> LettersAsTyped? {
        guard let kept = learned.asTyped(letters), kept.removed || remembers(letters, in: engine) else { return nil }
        return kept
    }

    private func remembers(_ letters: String, in engine: EnglishWordsEngine) -> Bool {
        config().map { EnglishWords.remembersLetters(letters, config: $0, removed: engine.removedKeys) } == true
    }

    private func followed(by text: String, letters: String, in engine: EnglishWordsEngine) {
        let asTyped = text == letters
        guard asTyped || text.lowercased() != letters.lowercased() else { return }
        guard asTyped || learned.asTyped(letters) != nil || engine.cameFirst(letters), remembers(letters, in: engine) else { return }
        guard asTyped else { return learned.otherPicked(for: letters) }
        learned.typedAsLetters(letters)
        noted(letters.count)
    }
}

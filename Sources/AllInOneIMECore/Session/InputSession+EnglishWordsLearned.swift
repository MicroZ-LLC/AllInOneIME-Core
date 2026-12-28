import Foundation

extension InputSession {
    func followLetters(of englishWords: EnglishWordsEngine) {
        let letters = services.learned
        englishWords.rawCommitted = { [weak self] in self?.learnEnglishWord($0) }
        englishWords.candidatePicked = { [weak self] in self?.candidatePicked($0, forLetters: $1) }
        englishWords.lettersAsTyped = { letters.asTyped($0) }
    }

    func removeCandidate(_ text: String) {
        services.removeCandidate(text)
        services.learned.forgetLetters(text)
    }

    private func candidatePicked(_ text: String, forLetters letters: String) {
        guard let englishWords else { return }
        let asTyped = LettersAsTyped.are(text, letters), held = services.englishWordsHeld
        let known = services.learned.asTyped(letters) != nil
        let worthKeeping = asTyped || known || englishWords.lettersPutFirst == EnglishWords.key(letters)
        guard worthKeeping || !held.isEmpty, lettersMayBeKept(letters, englishWords) else { return }
        let valid = services.suggestions.settingsValid()
        guard !asTyped || valid else { return holdEnglishWord(letters) }
        if !asTyped { held.drop(letters) }
        if known || valid && worthKeeping { services.learned.picked(text, forLetters: letters) }
    }

    private func lettersMayBeKept(_ letters: String, _ englishWords: EnglishWordsEngine) -> Bool {
        EnglishWords.learningConfig(
            in: FieldInfo(app: app, terminal: terminal, secure: field.secure),
            secureInput: fieldIsPrivate(unknown: true, untold: true), config: services.loadSettings
        ).map { EnglishWords.abbreviationMayBeKept(letters, config: $0, removed: englishWords.removedKeys) } ?? false
    }

    private func learnEnglishWord(_ typed: String) {
        guard let englishWords else { return }
        if EnglishWords.isAbbreviation(typed, fuzzy: englishWords.fuzzyPinyin, scheme: englishWords.scheme) {
            learnAbbreviation(typed, englishWords)
            return
        }
        guard
            EnglishWords.learns(
                typed, in: FieldInfo(app: app, terminal: terminal, secure: field.secure),
                secureInput: fieldIsPrivate(unknown: true, untold: true), config: services.loadSettings,
                known: englishWords.keys, dictionary: englishWords.dictionary,
                removed: englishWords.removedKeys, typedOnce: services.englishTypedOnce)
        else { return }
        if learned(typed, englishWords) { log.notice("learned an English word (\(typed.count) letters)") }
    }

    private func learnAbbreviation(_ typed: String, _ englishWords: EnglishWordsEngine) {
        guard lettersMayBeKept(typed, englishWords) else { return }
        guard services.suggestions.settingsValid() else { return holdEnglishWord(typed) }
        keepLetters(typed, englishWords)
    }

    private func keepLetters(_ typed: String, _ englishWords: EnglishWordsEngine) {
        let known = englishWords.keys.contains(EnglishWords.key(typed)) || englishWords.dictionary.contains(typed)
        services.learned.typedAsLetters(typed, known: known)
        if !known, learned(typed, englishWords) { log.notice("remembered letters put in as typed (\(typed.count) letters)") }
    }

    private func holdEnglishWord(_ typed: String) {
        services.englishWordsHeld.hold(typed, in: app)
        log.notice("held an English word until the settings parse (\(typed.count) letters)")
    }

    func learned(_ typed: String, _ englishWords: EnglishWordsEngine) -> Bool {
        guard services.suggestions.settingsValid() else {
            holdEnglishWord(typed)
            return false
        }
        englishWords.words.append(typed)
        services.learnEnglishWord(typed)
        return true
    }

    func makeEnglishWords(_ englishWords: EnglishWordsEngine, _ config: Config) {
        englishWords.fuzzyPinyin = config.fuzzyPinyin
        let jargon = services.jargon(config)
        let madeOf = EnglishWordsEngine.Words.madeOf(config, jargon: jargon)
        guard madeOf != englishWordsMadeOf else { return }
        englishWordsMadeOf = madeOf
        englishWords.made =
            EnglishWordsEngine.Words.ahead(for: madeOf) ?? EnglishWordsEngine.Words(EnglishWords.offered(config, jargon: jargon))
    }

    func learnHeldEnglishWords(_ config: Config) {
        guard let englishWords, !services.englishWordsHeld.isEmpty else { return }
        for (typed, app) in services.englishWordsHeld.take()
        where EnglishWords.allows(
            typed, in: app, config: config, known: englishWords.keys,
            dictionary: englishWords.dictionary, removed: englishWords.removedKeys)
        {
            if EnglishWords.isAbbreviation(typed, fuzzy: config.fuzzyPinyin, scheme: config.typedPinyin) {
                keepLetters(typed, englishWords)
                continue
            }
            guard learned(typed, englishWords) else { continue }
            log.notice("learned an English word held while the settings didn't parse (\(typed.count) letters)")
        }
    }
}

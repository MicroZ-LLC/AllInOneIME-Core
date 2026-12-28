import Foundation

extension InputSession {
    func followLetters(of englishWords: EnglishWordsEngine) {
        englishWords.rawCommitted = { [weak self] in
            guard let self else { return }
            if !EnglishWords.isAbbreviation($0, scheme: self.englishWords?.scheme ?? .full) { self.learnEnglishWord($0) }
            self.lettersFollowedBy($0, letters: $0)
        }
        englishWords.otherPicked = { [weak self] in self?.lettersFollowedBy($0, letters: $1) }
        englishWords.lettersAsTyped = { [weak self] in self?.lettersOffered($0) }
    }

    func removeCandidate(_ text: String) {
        defer { englishWords?.lettersPlaced = nil }
        if !text.containsHan, services.learned.asTyped(text) != nil {
            if isOfferedAsLetters(text) {
                removedCandidates.givesTheListAgain()
                return services.learned.neverOffer(text)
            }
            services.learned.forgetLetters(text)
        }
        removedCandidates.removed(text)
        services.removeCandidate(text)
    }

    private func isOfferedAsLetters(_ text: String) -> Bool {
        guard let englishWords, composer.engineState.pageNumber == 0 else { return false }
        let key = EnglishWords.key(text)
        return englishWords.rawInput == text && englishWords.lettersPlaced?.typed == key && !englishWords.keys.contains(key)
    }

    private func lettersOffered(_ letters: String) -> LettersAsTyped? {
        guard let kept = services.learned.asTyped(letters), kept.removed || remembersLetters(letters) else { return nil }
        return kept
    }

    private func remembersLetters(_ letters: String) -> Bool {
        guard services.suggestions.settingsValid(), let removed = englishWords?.removedKeys,
            let config = EnglishWords.learningConfig(
                in: FieldInfo(app: app, terminal: terminal, secure: field.secure),
                secureInput: fieldIsPrivate(unknown: true, untold: true), config: services.loadSettings)
        else { return false }
        return EnglishWords.remembersLetters(letters, config: config, removed: removed)
    }

    private func lettersFollowedBy(_ text: String, letters: String) {
        let word = text.trimmingCharacters(in: .alphanumerics.inverted)
        let asTyped = word == letters
        guard asTyped || EnglishWords.key(word) != EnglishWords.key(letters) else { return }
        guard asTyped || services.learned.asTyped(letters) != nil, remembersLetters(letters) else { return }
        guard asTyped else { return services.learned.otherPicked(for: letters) }
        services.learned.typedAsLetters(letters)
        log.notice("remembered letters put in as typed (\(letters.count) letters)")
    }

    func learned(_ typed: String, _ englishWords: EnglishWordsEngine) -> Bool {
        guard services.suggestions.settingsValid() else {
            services.englishWordsHeld.hold(typed, in: app)
            log.notice("held an English word until the settings parse (\(typed.count) letters)")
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
            guard learned(typed, englishWords) else { continue }
            log.notice("learned an English word held while the settings didn't parse (\(typed.count) letters)")
        }
    }
}

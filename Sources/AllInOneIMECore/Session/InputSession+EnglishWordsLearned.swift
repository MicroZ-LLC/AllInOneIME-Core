import Foundation

extension InputSession {
    func followLetters(of englishWords: EnglishWordsEngine) {
        lettersRemembered.follow(englishWords) { [weak self] in self?.learnEnglishWord($0) }
    }

    func removeCandidate(_ text: String) {
        guard !lettersRemembered.removed(text, in: englishWords) else { return }
        removedCandidates.removed(text)
        services.removeCandidate(text)
    }

    private var lettersRemembered: LettersRemembered {
        LettersRemembered(learned: services.learned, config: { [weak self] in self?.lettersConfig() }) { [log] in
            log.notice("remembered letters put in as typed (\($0) letters)")
        }
    }

    private func lettersConfig() -> Config? {
        guard services.suggestions.settingsValid() else { return nil }
        return EnglishWords.learningConfig(
            in: FieldInfo(app: app, terminal: terminal, secure: field.secure),
            secureInput: fieldIsPrivate(unknown: true, untold: true), config: services.loadSettings)
    }

    public func terminalTold(_ terminal: Bool) {
        guard field.terminal != terminal else { return }
        field.terminal = terminal
        keyField?.terminal = terminal
        englishModeWords = EnglishModeWords()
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

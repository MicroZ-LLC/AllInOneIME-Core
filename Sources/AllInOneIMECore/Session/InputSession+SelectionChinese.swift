import Foundation

extension InputSession {
    func connectSelectionChinese() {
        let converter = SelectionConverter(
            makeEngine: { [weak self] in
                guard let self, case let .engine(fresh) = services.levelOne(), fresh !== engine else { return nil }
                return fresh
            },
            isValid: { [weak self] in self?.services.engineIsValid($0) ?? false },
            dictionary: { [weak self] in self?.services.englishDictionary() })
        composer.selectionChinese.convert = { [weak self] selected in
            guard let self else { return nil }
            return converter.chinese(for: selected, config: services.loadSettings())
        }
        pinyinOffer.convert = { [weak self] typed in
            guard let self else { return nil }
            return converter.chinese(typed: typed, config: services.loadSettings())
        }
    }

    func instantRecipients(_ query: String) -> (rows: [Recipient], note: String?)? {
        guard let contacts = services.cachedContacts() else { return nil }
        let found = RecipientSearch.results(query, contacts: contacts, recent: services.loadRecentHandles())
        return (found, SessionTasks.recipientNote(found, query: query, contacts: contacts, language: UIText.language))
    }
}

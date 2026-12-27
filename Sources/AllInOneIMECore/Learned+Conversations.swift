import Foundation

extension LearnedStore {
    public static let conversationsKept = 500
    static let conversationTouch: TimeInterval = 24 * 60 * 60

    public func conversationLanguage(_ key: String?) -> Language? {
        guard let key else { return nil }
        return contents.withLock { $0.conversations[key]?.language }
    }

    public func conversationTyped(_ key: String, in language: Language, at date: Date = Date()) {
        let changed = contents.withLock { contents -> Bool in
            if let kept = contents.conversations[key], kept.language == language,
                date.timeIntervalSince(kept.last) < Self.conversationTouch
            {
                return false
            }
            contents.conversations[key] = ConversationLanguage(language: language, last: date)
            let over = contents.conversations.count - Self.conversationsKept
            if over > 0 {
                for old in contents.conversations.sorted(by: { $0.value.last < $1.value.last }).prefix(over) {
                    contents.conversations[old.key] = nil
                }
            }
            return true
        }
        if changed { keepSoon() }
    }

    struct ConversationLanguage: Codable, Equatable {
        var language: Language
        var last: Date
    }
}

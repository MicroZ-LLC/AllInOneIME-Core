extension EnglishWords {
    public final class Held: @unchecked Sendable {
        private let words = Locked<[(typed: String, app: String?)]>(initialState: [])

        public init() {}

        var isEmpty: Bool { words.withLock { $0.isEmpty } }

        func hold(_ typed: String, in app: String?) {
            words.withLock { $0.append((typed, app), keepingLast: TypedOnce.limit) }
        }

        func take() -> [(typed: String, app: String?)] {
            words.withLock { words in
                defer { words = [] }
                return words
            }
        }
    }
}

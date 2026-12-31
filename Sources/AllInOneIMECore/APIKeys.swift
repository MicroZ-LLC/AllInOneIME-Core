import Foundation

public enum APIKeys {
    public static let service = "AllInOneIME API key"
    public static let neverSynced: Set<String> = ["hosted"]
    static let cache = KeyCache()
    static let log = CoreLog(subsystem: "com.allinoneime.inputmethod.AllInOneIME", category: "keys")

    public static var keychain: Keychain {
        get { Platform.current.secrets }
        set { Platform.installed.withLock { $0.secrets = newValue } }
    }

    public static func load(_ provider: Provider) -> String? {
        load(account: provider.rawValue, variables: provider.keyVariables)
    }

    public static func load(_ provider: Provider, for host: String) throws -> String? {
        let host = host.lowercased()
        let account = provider.rawValue
        let attributes = keychain.attributes(account)
        guard let key = keychainKey(account: account, attributes: attributes) else {
            guard let (name, key) = shellVariable(provider.keyVariables) else { return nil }
            guard shellKeyGoes(provider, to: host) else { throw ProviderError.shellKeyForAnotherHost(provider, variable: name) }
            return key
        }
        guard let saved = savedHost(attributes) else {
            bind(account: account, to: host)
            return key
        }
        guard saved == host else { throw ProviderError.keyForAnotherHost(provider, saved: saved) }
        return key
    }

    private static func savedHost(_ attributes: ItemAttributes?) -> String? {
        guard let host = attributes?.comment, !host.isEmpty else { return nil }
        return host.lowercased()
    }

    private static func bind(account: String, to host: String) {
        _ = keychain.setComment(account, host)
        cache.restamp(account, stamp(account: account))
    }

    public static func load(account: String, variables: [String]) -> String? {
        if let key = keychainKey(account: account) { return key }
        return shellVariable(variables)?.key
    }

    private static func shellVariable(_ variables: [String]) -> (name: String, key: String)? {
        variables.lazy.compactMap { name in Platform.current.processes.loginEnvironment[name].map { (name, $0) } }.first
    }

    public static func shellKeyGoes(_ provider: Provider, to host: String) -> Bool {
        let host = host.lowercased()
        return host == HTTPProviders.host(of: .defaults(for: provider)) || HTTPProviders.isLoopback(host)
    }

    public enum Source: Equatable, Sendable {
        case keychain
        case environment(String)
        case none

        public func sent(by provider: Provider, to host: String?) -> Source {
            guard case .environment = self, !APIKeys.shellKeyGoes(provider, to: host ?? "") else { return self }
            return .none
        }

        public func sent(by provider: Provider, to host: String?, savedFor saved: String?) -> Source {
            if self == .keychain, let saved, !saved.isEmpty, saved.lowercased() != host?.lowercased() { return .none }
            return sent(by: provider, to: host)
        }

        public func sent(by provider: Provider, in config: Config) -> Source {
            sent(
                by: provider, to: HTTPProviders.host(of: config.settings(for: provider)),
                savedFor: self == .keychain ? APIKeys.savedHost(provider) : nil)
        }
    }

    public static func savedHost(_ provider: Provider) -> String? {
        savedHost(keychain.attributes(provider.rawValue))
    }

    public static func source(_ provider: Provider) -> Source {
        source(account: provider.rawValue, variables: provider.keyVariables)
    }

    public static func source(account: String, variables: [String]) -> Source {
        if hasKeychainKey(account: account) { return .keychain }
        if let name = variables.first(where: { Platform.current.processes.loginEnvironment[$0] != nil }) { return .environment(name) }
        return .none
    }

    public static func keychainKey(_ provider: Provider) -> String? {
        keychainKey(account: provider.rawValue)
    }

    public static func hasKeychainKey(account: String, in store: Keychain = keychain) -> Bool {
        stamp(account: account, in: store) != nil
    }

    public static func keychainKey(account: String) -> String? {
        keychainKey(account: account, attributes: keychain.attributes(account))
    }

    private static func keychainKey(account: String, attributes: ItemAttributes?) -> String? {
        cache.key(account, stamp: attributes.map(stamp(_:))) { readKey(account: account) }
    }

    static func stamp(account: String, in store: Keychain = keychain) -> KeyCache.Stamp? {
        store.attributes(account).map(stamp(_:))
    }

    private static func stamp(_ attributes: ItemAttributes) -> KeyCache.Stamp {
        KeyCache.Stamp(created: attributes.created, modified: attributes.modified)
    }

    private static func readKey(account: String) -> String? {
        guard let key = keychain.read(account), !key.isEmpty else { return nil }
        return key
    }

    public static func save(_ key: String, for provider: Provider, host: String? = nil) throws {
        try save(key, account: provider.rawValue, label: "AllInOneIME: \(provider.displayName)", host: host)
    }

    public static func save(
        _ key: String, account: String, label: String, host: String? = nil,
        in store: Keychain = keychain
    ) throws {
        let key = key.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !key.isEmpty else { throw EmptyKey() }
        defer { cache.forget(account) }
        let status = store.write(account, key, label, host?.lowercased() ?? "", ending(of: key), Platform.current.clock.now)
        guard status == .ok else {
            log.error("key not saved: \(account) (\(status.code))")
            throw KeychainError(status: status.code, message: store.message(status.code))
        }
        log.notice("key saved: \(account)")
    }

    public static func remove(_ provider: Provider) throws {
        try remove(account: provider.rawValue)
    }

    public static func remove(account: String, in store: Keychain = keychain) throws {
        defer { cache.forget(account) }
        let status = store.delete(account)
        guard status == .ok || status == .notFound else {
            log.error("key not removed: \(account) (\(status.code))")
            throw KeychainError(status: status.code, message: store.message(status.code))
        }
        if status == .ok { log.notice("key removed: \(account)") }
    }

    public static func ending(of key: String) -> String? {
        let key = key.trimmingCharacters(in: .whitespacesAndNewlines)
        return key.count >= 12 ? String(key.suffix(4)) : nil
    }

    public static func keyEnding(account: String, in store: Keychain = keychain) -> String? {
        store.attributes(account)?.ending
    }

    public struct EmptyKey: Error, LocalizedError {
        public init() {}
        public var errorDescription: String? { "Nothing to save: the key is empty" }
    }

    public struct ItemAttributes: Equatable, Sendable {
        public var created: Date?
        public var modified: Date?
        public var comment: String?
        public var ending: String?
        public var label: String?
        public var saved: Date?

        public init(
            created: Date?, modified: Date?, comment: String?, ending: String? = nil, label: String? = nil,
            saved: Date? = nil
        ) {
            self.created = created
            self.modified = modified
            self.comment = comment
            self.ending = ending
            self.label = label
            self.saved = saved
        }

        public var changed: Date? { saved ?? modified }
    }

    static func endingAttribute(_ ending: String?) -> Data { Data((ending.map { "ends:" + $0 } ?? "").utf8) }
    static func ending(fromAttribute data: Data?) -> String? {
        guard let data, let text = String(data: data, encoding: .utf8), text.hasPrefix("ends:") else { return nil }
        let ending = String(text.dropFirst(5))
        return ending.count == 4 ? ending : nil
    }

    static func savedAttribute(_ saved: Date) -> String { "saved:" + savedFormat().string(from: saved) }
    static func saved(fromAttribute text: String?) -> Date? {
        guard let text, text.hasPrefix("saved:") else { return nil }
        return savedFormat().date(from: String(text.dropFirst(6)))
    }
    private static func savedFormat() -> ISO8601DateFormatter {
        let format = ISO8601DateFormatter()
        format.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        return format
    }

    public enum KeychainStatus: Equatable, Sendable {
        case ok
        case notFound
        case failed(Int32)

        public var code: Int32 {
            switch self {
            case .ok: return 0
            case .notFound: return -25300
            case let .failed(code): return code
            }
        }
    }

    public struct Keychain: Sendable {
        public enum Kind: Sendable {
            case legacy
            case synced
            case memory
        }

        public var kind: Kind
        public var accounts: @Sendable () -> [String]
        public var attributes: @Sendable (_ account: String) -> ItemAttributes?
        public var read: @Sendable (_ account: String) -> String?
        public var write:
            @Sendable (
                _ account: String, _ key: String, _ label: String, _ comment: String, _ ending: String?,
                _ saved: Date?
            ) -> KeychainStatus
        public var setComment: @Sendable (_ account: String, _ comment: String) -> KeychainStatus
        public var delete: @Sendable (_ account: String) -> KeychainStatus
        public var message: @Sendable (_ code: Int32) -> String?
        public var add:
            (
                @Sendable (
                    _ account: String, _ key: String, _ label: String, _ comment: String, _ ending: String?,
                    _ saved: Date?
                ) -> KeychainStatus
            )?
        public var listing: (@Sendable () throws -> [String])?
        public var reading: (@Sendable (_ account: String) throws -> String?)?

        public init(
            kind: Kind = .memory, accounts: @escaping @Sendable () -> [String] = { [] },
            attributes: @escaping @Sendable (String) -> ItemAttributes?, read: @escaping @Sendable (String) -> String?,
            write: @escaping @Sendable (String, String, String, String, String?, Date?) -> KeychainStatus,
            setComment: @escaping @Sendable (String, String) -> KeychainStatus,
            delete: @escaping @Sendable (String) -> KeychainStatus,
            message: @escaping @Sendable (Int32) -> String? = { _ in nil },
            add: (@Sendable (String, String, String, String, String?, Date?) -> KeychainStatus)? = nil,
            listing: (@Sendable () throws -> [String])? = nil,
            reading: (@Sendable (String) throws -> String?)? = nil
        ) {
            self.kind = kind
            self.accounts = accounts
            self.attributes = attributes
            self.read = read
            self.write = write
            self.setComment = setComment
            self.delete = delete
            self.message = message
            self.add = add
            self.listing = listing
            self.reading = reading
        }

        public func listedAccounts() throws -> [String] {
            if let listing { return try listing() }
            return accounts()
        }

        public func readKey(_ account: String) throws -> String? {
            if let reading { return try reading(account) }
            return read(account)
        }

        public static let duplicateItem: Int32 = -25299

        public func adding(
            _ account: String, _ key: String, _ label: String, _ comment: String, _ ending: String?,
            _ saved: Date?
        ) -> KeychainStatus {
            if let add { return add(account, key, label, comment, ending, saved) }
            guard attributes(account) == nil else { return .failed(Self.duplicateItem) }
            return write(account, key, label, comment, ending, saved)
        }

        public static let unavailable = Keychain(
            attributes: { _ in nil }, read: { _ in nil }, write: { _, _, _, _, _, _ in .failed(-4) }, setComment: { _, _ in .notFound },
            delete: { _ in .notFound }, message: { _ in "No secret store on this platform" })

        public static func inMemory() -> Keychain {
            final class Items: @unchecked Sendable {
                let lock = NSLock()
                var items:
                    [String: (
                        key: String, label: String, comment: String, ending: String?, created: Date, modified: Date,
                        saved: Date?
                    )] = [:]
            }
            let store = Items()
            return Keychain(
                kind: .memory,
                accounts: { store.lock.withLock { store.items.keys.sorted() } },
                attributes: { account in
                    store.lock.withLock {
                        store.items[account].map {
                            ItemAttributes(
                                created: $0.created, modified: $0.modified, comment: $0.comment, ending: $0.ending,
                                label: $0.label, saved: $0.saved)
                        }
                    }
                },
                read: { account in store.lock.withLock { store.items[account]?.key } },
                write: { account, key, label, comment, ending, saved in
                    store.lock.withLock {
                        let now = Platform.current.clock.now, old = store.items[account]
                        store.items[account] = (key, label, comment, ending, old?.created ?? now, now, saved ?? old?.saved)
                    }
                    return .ok
                },
                setComment: { account, comment in
                    store.lock.withLock {
                        guard store.items[account] != nil else { return .notFound }
                        store.items[account]?.comment = comment
                        store.items[account]?.modified = Platform.current.clock.now
                        return .ok
                    }
                },
                delete: { account in
                    store.lock.withLock { store.items.removeValue(forKey: account) == nil ? .notFound : .ok }
                })
        }
    }

    final class KeyCache: @unchecked Sendable {
        struct Stamp: Equatable {
            var created: Date?
            var modified: Date?
        }

        private var keys: [String: (stamp: Stamp, key: String)] = [:]
        private var generations: [String: Int] = [:]
        private var readers: [String: NSLock] = [:]
        private let lock = NSLock()

        func key(_ account: String, stamp: Stamp?, read: () -> String?) -> String? {
            guard let stamp else {
                forget(account)
                return nil
            }
            if let key = kept(account, stamp) { return key }
            let reader = lock.withLock {
                if let reader = readers[account] { return reader }
                let reader = NSLock()
                readers[account] = reader
                return reader
            }
            reader.lock()
            defer { reader.unlock() }
            if let key = kept(account, stamp) { return key }
            let generation = lock.withLock { generations[account, default: 0] }
            guard let key = read() else { return nil }
            lock.withLock { if generations[account, default: 0] == generation { keys[account] = (stamp, key) } }
            return key
        }

        func restamp(_ account: String, _ stamp: Stamp?) {
            lock.withLock { keys[account] = stamp.flatMap { stamp in keys[account].map { (stamp, $0.key) } } }
        }

        func forget(_ account: String) {
            lock.withLock {
                keys[account] = nil
                generations[account, default: 0] += 1
            }
        }

        private func kept(_ account: String, _ stamp: Stamp) -> String? {
            lock.withLock { keys[account].flatMap { $0.stamp == stamp ? $0.key : nil } }
        }
    }

    public struct KeychainError: Error, LocalizedError {
        public let status: Int32
        public let message: String?

        public init(status: Int32, message: String? = nil) {
            self.status = status
            self.message = message
        }

        public var errorDescription: String? { message ?? "Keychain error \(status)" }
    }
}

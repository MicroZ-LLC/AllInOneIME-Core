import Foundation

public enum KeySync {
    public static let accessGroup = "9SR8N3UD5Y.com.allinoneime.shared"

    public static let replacedService = "AllInOneIME replaced API key"

    public static let replacedLabelSuffix = " (replaced)"

    public struct Moves: Equatable, Sendable {
        public var moved: [String] = []
        public var waiting: [String] = []
        public var superseded: [String] = []
        public var setAside: [String] = []
        public var mismatched: [String] = []

        public init() {}

        public var isComplete: Bool { waiting.isEmpty && mismatched.isEmpty }

        public var remaining: [String] { Array(Set(waiting + mismatched)).sorted() }
    }

    static func newer(_ a: APIKeys.ItemAttributes, than b: APIKeys.ItemAttributes, now: Date = Platform.current.clock.now) -> Bool {
        let latest = now.addingTimeInterval(clockSkew)
        func when(_ item: APIKeys.ItemAttributes) -> Date {
            let changed = item.changed ?? .distantPast
            return changed > latest ? .distantPast : changed
        }
        return when(a) > when(b)
    }

    static let clockSkew: TimeInterval = 24 * 60 * 60

    @discardableResult
    public static func merge(
        from: APIKeys.Keychain, into: APIKeys.Keychain, aside: APIKeys.Keychain,
        only: Set<String>? = nil
    ) throws -> Moves {
        try merge(from: from, into: into, aside: aside, only: only, changedHere: ChangedHere(), since: 0)
    }

    static func merge(
        from: APIKeys.Keychain, into: APIKeys.Keychain, aside: APIKeys.Keychain, only: Set<String>?,
        changedHere: ChangedHere, since: Int, stop: () -> Bool = { false }
    ) throws -> Moves {
        var moves = Moves()
        let keepsFrom = from.kind == .synced
        for account in try from.listedAccounts() where !APIKeys.neverSynced.contains(account) && only?.contains(account) != false {
            guard let theirs = from.attributes(account) else { continue }
            let ours = into.attributes(account)
            let wins = ours.map { newer(theirs, than: $0) } ?? true
            var current: String?
            if ours != nil, wins || !keepsFrom {
                guard let key = into.read(account), !key.isEmpty else {
                    APIKeys.log.error("key not moved: \(account): the item it would meet can't be read; tried again later")
                    moves.mismatched.append(account)
                    continue
                }
                current = key
            }
            guard wins || !keepsFrom else {
                moves.superseded.append(account)
                continue
            }
            let found = Found(
                account: account, theirs: theirs, ours: ours, key: from.read(account).flatMap { $0.isEmpty ? nil : $0 },
                current: current, wins: wins)
            switch try changedHere.write(
                account, since: since, unless: stop, { try place(found, from: from, into: into, aside: aside, moves: &moves) })
            {
            case .written: continue
            case .skipped:
                APIKeys.log.notice("key left as it is: \(account): removed or saved on this Mac, or key sync turned off, while keys moved")
            case .madeAgain:
                APIKeys.log.notice("key as this Mac left it: \(account): removed or saved here while it moved, made again after")
            }
            moves.mismatched.append(account)
        }
        if !moves.moved.isEmpty || !moves.waiting.isEmpty || !moves.mismatched.isEmpty || !moves.setAside.isEmpty {
            APIKeys.log.notice(
                "keys merged from \(String(describing: from.kind)) into \(String(describing: into.kind)): \(moves.moved.joined(separator: ", ")) moved; waiting for their first use (they ask for the password): \(moves.waiting.joined(separator: ", ")); \(moves.superseded.count) newer there already, \(moves.setAside.count) replaced copies kept, \(moves.mismatched.count) tried again later"
            )
        }
        return moves
    }

    struct Found {
        let account: String
        let theirs: APIKeys.ItemAttributes, ours: APIKeys.ItemAttributes?
        let key: String?, current: String?
        let wins: Bool
    }

    private static func place(
        _ found: Found, from: APIKeys.Keychain, into: APIKeys.Keychain, aside: APIKeys.Keychain,
        moves: inout Moves
    ) throws {
        let account = found.account, keepsFrom = from.kind == .synced
        guard found.wins else {
            if let key = found.key {
                if key == found.current, into.kind != .synced || aside.attributes(account) != nil {
                    _ = from.delete(account)
                } else if setAside(account, key: key, attributes: found.theirs, in: aside) {
                    _ = from.delete(account)
                    moves.setAside.append(account)
                } else {
                    moves.mismatched.append(account)
                }
            }
            moves.superseded.append(account)
            return
        }
        guard let key = found.key else {
            moves.waiting.append(account)
            return
        }
        if let ours = found.ours, let current = found.current, current != key {
            guard setAside(account, key: current, attributes: ours, in: aside) else {
                moves.mismatched.append(account)
                return
            }
            moves.setAside.append(account)
        } else if !keepsFrom, into.kind == .synced, found.ours == nil || aside.attributes(account) == nil {
            guard setAside(account, key: key, attributes: found.theirs, in: aside) else {
                moves.mismatched.append(account)
                return
            }
            moves.setAside.append(account)
        }
        switch try copy(account, key: key, attributes: found.theirs, into: into, hadOne: found.ours != nil) {
        case .copied:
            if !keepsFrom {
                let deleted = from.delete(account)
                if deleted != .ok && deleted != .notFound {
                    APIKeys.log.error("key moved but not deleted where it was: \(account) (\(deleted.code))")
                }
            }
            moves.moved.append(account)
        case .mismatched, .taken:
            moves.mismatched.append(account)
        }
    }

    enum Copy { case copied, mismatched, taken }

    static func setAside(_ account: String, key: String, attributes: APIKeys.ItemAttributes, in aside: APIKeys.Keychain) -> Bool {
        let label = attributes.label ?? APIKeys.label(account: account)
        let status = aside.write(
            account, key, label.hasSuffix(replacedLabelSuffix) ? label : label + replacedLabelSuffix,
            attributes.comment ?? "", attributes.ending ?? APIKeys.ending(of: key), attributes.changed)
        guard status == .ok, aside.read(account) == key else {
            APIKeys.log.error("replaced copy not kept: \(account) (\(status.code)); the key stays where it was")
            return false
        }
        APIKeys.log.notice("replaced copy kept: \(account)")
        return true
    }

    static func copy(
        _ account: String, key: String, attributes: APIKeys.ItemAttributes, into store: APIKeys.Keychain,
        hadOne: Bool
    ) throws -> Copy {
        let label = attributes.label ?? APIKeys.label(account: account), comment = attributes.comment ?? ""
        let ending = attributes.ending ?? APIKeys.ending(of: key)
        let status =
            hadOne
            ? store.write(account, key, label, comment, ending, attributes.changed)
            : store.adding(account, key, label, comment, ending, attributes.changed)
        if !hadOne, status == .failed(APIKeys.Keychain.duplicateItem) {
            APIKeys.log.notice("key not moved: \(account): an item arrived there meanwhile; compared at the next merge")
            return .taken
        }
        guard status == .ok else {
            APIKeys.log.error("key not moved: \(account) (\(status.code))")
            throw APIKeys.KeychainError(status: status.code, message: store.message(status.code))
        }
        guard store.read(account) == key else {
            if hadOne {
                APIKeys.log.error(
                    "key not moved: \(account): its copy doesn't read back as written; the original is kept, and the item that was there")
            } else {
                APIKeys.log.error("key not moved: \(account): its copy doesn't read back as written; the original is kept")
                _ = store.delete(account)
            }
            return .mismatched
        }
        return .copied
    }

    public enum Marker: Equatable, Sendable {
        case moving
        case done
        case copyingBack([String])

        static let copyingBackLine = "copying back"

        public init(text: String) {
            let lines = text.split(whereSeparator: \.isNewline).map { $0.trimmingCharacters(in: .whitespaces) }
                .filter { !$0.isEmpty }
            switch lines.first {
            case "moving": self = .moving
            case Self.copyingBackLine: self = .copyingBack(Array(Set(lines.dropFirst())).sorted())
            default: self = .done
            }
        }

        public var text: String {
            switch self {
            case .moving: return "moving"
            case .done: return "done"
            case let .copyingBack(accounts): return ([Self.copyingBackLine] + accounts).joined(separator: "\n") + "\n"
            }
        }

        public var syncing: Bool {
            if case .copyingBack = self { return false }
            return true
        }

        public static func url(besides stateURL: URL) -> URL {
            stateURL.deletingLastPathComponent().appendingPathComponent("keys-synced")
        }

        public static func read(at url: URL) -> Marker? {
            FileManager.default.contents(atPath: url.path).map { Marker(text: String(decoding: $0, as: UTF8.self)) }
        }
    }

    public final class Stores: Sendable {
        public let synced: APIKeys.Keychain
        public let login: APIKeys.Keychain
        public let replaced: APIKeys.Keychain
        let quietLogin: APIKeys.Keychain
        let quietReplaced: APIKeys.Keychain
        private let on: Locked<(syncing: Bool, offs: Int)>
        private let removedHere = Locked<(@Sendable (String) -> Void)?>(initialState: nil)
        private let changedHere = ChangedHere()

        public init(
            login: APIKeys.Keychain, synced: APIKeys.Keychain, replaced: APIKeys.Keychain,
            quietLogin: APIKeys.Keychain? = nil, quietReplaced: APIKeys.Keychain? = nil, syncing: Bool = false
        ) {
            self.login = login
            self.synced = synced
            self.replaced = replaced
            self.quietLogin = quietLogin ?? login
            self.quietReplaced = quietReplaced ?? replaced
            on = Locked(initialState: (syncing, 0))
        }

        public var syncing: Bool { on.withLock { $0.syncing } }

        public struct Moment: Sendable {
            let changes: Int, offs: Int
        }

        public func now() -> Moment { Moment(changes: changedHere.now(), offs: on.withLock { $0.offs }) }

        public func turnOff() {
            on.withLock {
                $0.syncing = false
                $0.offs += 1
            }
        }

        public var store: APIKeys.Keychain {
            let on = self.on, removedHere = self.removedHere, changedHere = self.changedHere
            return APIKeys.Keychain.routed(
                login: login, synced: synced, replaced: replaced, syncs: { on.withLock { $0.syncing } },
                removedHere: { account in removedHere.withLock { $0 }?(account) },
                coordinateMove: { account in
                    let before = (changes: changedHere.now(), offs: on.withLock { $0.offs })
                    let stillSyncing: @Sendable () -> Bool = {
                        on.withLock { $0.syncing && $0.offs == before.offs }
                    }
                    return { writes in
                        _ = try? changedHere.write(account, since: before.changes, unless: { !stillSyncing() }) {
                            writes(stillSyncing)
                        }
                    }
                },
                coordinateChange: { account, made, change in
                    changedHere.change(account, made: made, change)
                }
            )
        }

        public func whenRemovedHere(_ handler: (@Sendable (String) -> Void)?) {
            removedHere.withLock { $0 = handler }
        }

        public func copyBackList() -> [String] {
            (try? listCopyBack()) ?? []
        }

        public func listCopyBack() throws -> [String] {
            try synced.listedAccounts().filter { !APIKeys.neverSynced.contains($0) }
        }

        @discardableResult
        public func start(syncing: Bool, since moment: Moment? = nil) -> Bool {
            on.withLock { state in
                guard !syncing || moment.map({ $0.offs == state.offs }) ?? true else { return false }
                state.syncing = syncing
                return true
            }
        }

        @discardableResult
        public func turn(syncing: Bool, only: Set<String>? = nil, since moment: Moment? = nil) throws -> Moves {
            let moment = moment ?? now()
            guard start(syncing: syncing, since: moment) else { throw TurnedOff() }
            guard syncing else {
                return try KeySync.merge(
                    from: synced, into: quietLogin, aside: quietReplaced, only: only, changedHere: changedHere,
                    since: moment.changes)
            }
            let on = self.on
            return try KeySync.merge(
                from: quietLogin, into: synced, aside: quietReplaced, only: nil, changedHere: changedHere,
                since: moment.changes, stop: { on.withLock { $0.offs } != moment.offs })
        }
    }

    public struct TurnedOff: Error {}

    public static var system: Stores? {
        #if os(macOS)
        return appleStores
        #else
        return nil
        #endif
    }
}

extension APIKeys {
    public static func label(account: String) -> String {
        Provider(rawValue: account).map { "AllInOneIME: \($0.displayName)" } ?? "AllInOneIME: \(account)"
    }
}

extension APIKeys.Keychain {
    public static func routed(
        login: Self, synced: Self, replaced: Self, syncs: @escaping @Sendable () -> Bool,
        removedHere: @escaping @Sendable (String) -> Void = { _ in },
        coordinateMove: @escaping @Sendable (String) -> (((() -> Bool) -> Void) -> Void) = { _ in { writes in writes { true } } },
        coordinateChange:
            @escaping @Sendable (
                String, @escaping @Sendable (APIKeys.KeychainStatus) -> Bool, @escaping @Sendable () -> APIKeys.KeychainStatus
            ) -> APIKeys.KeychainStatus = { _, _, change in change() }
    ) -> Self {
        @Sendable func syncing(_ account: String) -> Bool { syncs() && !APIKeys.neverSynced.contains(account) }
        @Sendable func holder(_ account: String) -> (store: Self, attributes: APIKeys.ItemAttributes, login: Bool)? {
            if syncing(account), let found = synced.attributes(account) { return (synced, found, false) }
            return login.attributes(account).map { (login, $0, true) }
        }
        return Self(
            kind: .synced,
            accounts: { syncs() ? Array(Set(synced.accounts() + login.accounts())).sorted() : login.accounts() },
            attributes: { holder($0)?.attributes },
            read: { account in
                let runMove = coordinateMove(account)
                guard let found = holder(account), let key = found.store.read(account) else { return nil }
                guard found.login, syncing(account), !key.isEmpty else { return key }
                runMove { stillSyncing in
                    guard stillSyncing(), synced.attributes(account) == nil, login.attributes(account) != nil else { return }
                    guard KeySync.setAside(account, key: key, attributes: found.attributes, in: replaced) else { return }
                    guard stillSyncing(),
                        (try? KeySync.copy(account, key: key, attributes: found.attributes, into: synced, hadOne: false)) == .copied
                    else { return }
                    if stillSyncing() { _ = login.delete(account) }
                    APIKeys.log.notice("key moved from the login keychain at its first use: \(account)")
                }
                return key
            },
            write: { account, key, label, comment, ending, saved in
                let sync = syncs()
                return coordinateChange(account, { $0 == .ok }) {
                    guard sync else {
                        let status = login.write(account, key, label, comment, ending, saved)
                        if status == .ok { removedHere(account) }
                        return status
                    }
                    return (!APIKeys.neverSynced.contains(account) ? synced : login).write(account, key, label, comment, ending, saved)
                }
            },
            setComment: { account, comment in holder(account)?.store.setComment(account, comment) ?? .notFound },
            delete: { account in
                let everywhere = syncs()
                return coordinateChange(account, { $0 == .ok || $0 == .notFound }) {
                    let first = login.delete(account)
                    guard first == .ok || first == .notFound else { return first }
                    let statuses = [first] + (everywhere ? [replaced, synced] : [replaced]).map { $0.delete(account) }
                    if let failure = statuses.first(where: { $0 != .ok && $0 != .notFound }) { return failure }
                    if !everywhere { removedHere(account) }
                    return statuses.contains(.ok) ? .ok : .notFound
                }
            },
            message: { code in (syncs() ? synced.message(code) : nil) ?? login.message(code) })
    }
}

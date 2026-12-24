import Foundation

public final class VaultRoots: Sendable {
    public static let shared = VaultRoots()

    public enum Answer: Equatable, Sendable {
        case vault(URL)
        case noVault
        case unknown

        public var isVault: Bool {
            if case .vault = self { return true }
            return false
        }
    }

    private struct Entry {
        var answer: Answer
        var checked: Date
    }

    private struct State {
        var entries: [String: Entry] = [:]
        var running: [String: DispatchGroup] = [:]
    }

    private let state = Locked(initialState: State())
    private let find: @Sendable (URL) -> URL?
    private let now: @Sendable () -> Date
    public let timeout: TimeInterval
    public let retryAfter: TimeInterval

    public init(timeout: TimeInterval = 1, retryAfter: TimeInterval = 60,
                now: @escaping @Sendable () -> Date = { [clock = Platform.current.clock] in clock.now },
                find: @escaping @Sendable (URL) -> URL? = { MarkdownFolderDestination.vaultRoot(of: $0) }) {
        self.timeout = timeout
        self.retryAfter = retryAfter
        self.now = now
        self.find = find
    }

    public func cached(_ folder: URL) -> Answer {
        let key = Self.key(folder)
        let (answer, start) = state.withLock { state -> (Answer, DispatchGroup?) in
            let entry = state.entries[key]
            guard state.running[key] == nil, entry.map({ now().timeIntervalSince($0.checked) >= retryAfter }) ?? true else {
                return (entry?.answer ?? .unknown, nil)
            }
            return (entry?.answer ?? .unknown, begin(key, in: &state))
        }
        if let start { run(folder, key: key, group: start) }
        return answer
    }

    public func lookUp(_ folder: URL, fresh: Bool = false) -> Answer {
        let key = Self.key(folder)
        let (remembered, group, started) = state.withLock { state -> (Answer?, DispatchGroup?, Bool) in
            let entry = state.entries[key]
            let young = entry.map { now().timeIntervalSince($0.checked) < retryAfter } ?? false
            if let entry, young, entry.answer == .unknown { return (.unknown, nil, false) }
            if let running = state.running[key] { return (nil, running, false) }
            if let entry, young, !fresh { return (entry.answer, nil, false) }
            return (nil, begin(key, in: &state), true)
        }
        if let remembered { return remembered }
        guard let group else { return .unknown }
        if started { run(folder, key: key, group: group) }
        guard group.wait(timeout: .now() + timeout) == .success else {
            state.withLock { state in
                if state.running[key] != nil { state.entries[key] = Entry(answer: .unknown, checked: now()) }
            }
            return .unknown
        }
        return state.withLock { $0.entries[key]?.answer } ?? .unknown
    }

    public func forget() {
        state.withLock { $0.entries = [:] }
    }

    private func begin(_ key: String, in state: inout State) -> DispatchGroup {
        let group = DispatchGroup()
        group.enter()
        state.running[key] = group
        return group
    }

    private func run(_ folder: URL, key: String, group: DispatchGroup) {
        let (find, now) = (self.find, self.now)
        DispatchQueue(label: "AllInOneIME.VaultRoots", qos: .utility).async { [state] in
            let root = find(folder)
            state.withLock { state in
                state.entries[key] = Entry(answer: root.map(Answer.vault) ?? .noVault, checked: now())
                state.running[key] = nil
            }
            group.leave()
        }
    }

    static func key(_ folder: URL) -> String { folder.standardizedFileURL.path }
}

import Foundation

enum QuestionsSwitchOff {
    private struct Off {
        let older: Int
        let config: String
        var cleared = false
        var saved = false
    }

    private struct State {
        var queued = 0
        var pending: [Int: String] = [:]
        var offs: [String: Off] = [:]
        var floors: [String: (older: Int, cleared: Bool)] = [:]
    }

    private static let state = Locked<State>(initialState: State())

    static let mergeTicket = 0

    private static func key(_ url: URL) -> String { url.standardizedFileURL.path }

    static func begin(_ url: URL, config: URL) {
        state.withLock { state in
            state.floors[key(url)] = (state.queued, false)
            state.offs[key(url)] = Off(older: state.queued, config: key(config))
        }
    }

    static func queue(_ url: URL) -> Int {
        state.withLock { state in
            state.queued += 1
            state.pending[state.queued] = key(url)
            return state.queued
        }
    }

    static func ran(_ ticket: Int) {
        state.withLock { _ = $0.pending.removeValue(forKey: ticket) }
    }

    static func forgotten(_ ticket: Int, at url: URL) -> Bool {
        state.withLock { state in state.floors[key(url)].map { $0.cleared && ticket <= $0.older } ?? false }
    }

    static func isOn(_ url: URL) -> Bool {
        state.withLock { $0.offs[key(url)] != nil }
    }

    static func written(_ url: URL, questions: Bool, queued: Int? = nil) {
        state.withLock { state in
            let key = key(url)
            guard var off = state.offs[key], queued.map({ $0 > off.older }) ?? true else { return }
            if questions {
                if off.cleared { state.offs[key] = nil }
            } else {
                off.cleared = true
                state.floors[key]?.cleared = true
                state.offs[key] = off.saved ? nil : off
            }
        }
    }

    static func saveFailed(_ url: URL) {
        configSaved(url, remember: false)
    }

    static func switchedOn(_ url: URL) {
        configSaved(url, remember: false)
    }

    static func configSaved(_ url: URL, remember: Bool) {
        guard !remember else { return }
        state.withLock { state in
            let config = key(url)
            for (file, var off) in state.offs where off.config == config {
                off.saved = true
                state.offs[file] = off.cleared ? nil : off
            }
        }
    }

    static func holds(_ url: URL, complete: Bool) -> Bool {
        state.withLock { state in
            let key = key(url)
            guard state.offs[key] != nil else { return false }
            guard complete, !state.pending.values.contains(key) else { return true }
            state.offs[key] = nil
            return false
        }
    }
}

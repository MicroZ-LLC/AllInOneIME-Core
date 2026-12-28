import Foundation
@testable import AllInOneIMECore

final class HostedRoutesClock: Sendable {
    private struct Entry {
        let at: TimeInterval
        let fire: @Sendable (_ isDue: Bool) -> Void
    }

    private struct State {
        var now: TimeInterval = 0
        var nextID = 0
        var entries: [Int: Entry] = [:]
        var activity = 0
    }

    private static let quiet = Duration.milliseconds(12)
    private let state = Locked(initialState: State())

    var now: TimeInterval { state.withLock { $0.now } }
    var pending: Int { state.withLock { $0.entries.count } }

    static func rounded(_ time: TimeInterval) -> TimeInterval { (time * 1_000_000).rounded() / 1_000_000 }

    func noteActivity() { state.withLock { $0.activity += 1 } }

    @discardableResult
    func after(_ delay: TimeInterval, _ fire: @escaping @Sendable (_ isDue: Bool) -> Void) -> Int {
        state.withLock { state in
            state.activity += 1
            state.nextID += 1
            state.entries[state.nextID] = Entry(at: Self.rounded(state.now + delay), fire: fire)
            return state.nextID
        }
    }

    func drop(_ id: Int) {
        let entry = state.withLock { state in
            state.activity += 1
            return state.entries.removeValue(forKey: id)
        }
        entry?.fire(false)
    }

    func sleep(_ delay: TimeInterval) async throws {
        let sleeper = Locked<(id: Int?, isCancelled: Bool)>(initialState: (nil, false))
        try await withTaskCancellationHandler {
            try await withCheckedThrowingContinuation { (continuation: CheckedContinuation<Void, any Error>) in
                let id = after(delay) { isDue in
                    continuation.resume(with: isDue ? .success(()) : .failure(CancellationError()))
                }
                let isCancelled = sleeper.withLock { sleeper in
                    sleeper.id = id
                    return sleeper.isCancelled
                }
                if isCancelled { drop(id) }
            }
        } onCancel: {
            let id = sleeper.withLock { sleeper in
                sleeper.isCancelled = true
                return sleeper.id
            }
            if let id { drop(id) }
        }
    }

    func settle() async {
        var seen = state.withLock { $0.activity }, hops = 0, since = ContinuousClock.now
        while hops < 40 || since.duration(to: .now) < Self.quiet {
            await Task.detached(priority: .utility) { await Task.yield() }.value
            let activity = state.withLock { $0.activity }
            if activity != seen { (hops, since) = (0, .now) }
            hops += 1
            seen = activity
            if hops > 40 { try? await Task.sleep(for: .milliseconds(1)) }
        }
    }

    func advance(to time: TimeInterval) async {
        await settle()
        while let due = nextDue(before: time) {
            for entry in due { entry.fire(true) }
            await settle()
        }
        state.withLock { $0.now = max($0.now, time) }
        await settle()
    }

    private func nextDue(before time: TimeInterval) -> [Entry]? {
        state.withLock { state in
            guard let first = state.entries.values.map(\.at).min(), first <= time else { return nil }
            state.now = max(state.now, first)
            let due = state.entries.filter { $0.value.at == first }
            for id in due.keys { state.entries[id] = nil }
            return due.sorted { $0.key < $1.key }.map(\.value)
        }
    }
}

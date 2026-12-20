import Foundation
import AllInOneIMECore

public final class TestTurn: Sendable {
    private struct State {
        var taken = false
        var waiting: [CheckedContinuation<Void, Never>] = []
    }

    private let state = Locked(initialState: State())
    @TaskLocal private static var held: Set<ObjectIdentifier> = []

    public init() {}

    public var isHeld: Bool { Self.held.contains(ObjectIdentifier(self)) }

    public func run<T>(_ body: () throws -> T) async rethrows -> T {
        if isHeld { return try body() }
        await take()
        defer { pass() }
        return try Self.$held.withValue(Self.held.union([ObjectIdentifier(self)]), operation: body)
    }

    private func take() async {
        await withCheckedContinuation { (continuation: CheckedContinuation<Void, Never>) in
            let free = state.withLock { state -> Bool in
                guard state.taken else {
                    state.taken = true
                    return true
                }
                state.waiting.append(continuation)
                return false
            }
            if free { continuation.resume() }
        }
    }

    private func pass() {
        let next = state.withLock { state -> CheckedContinuation<Void, Never>? in
            guard !state.waiting.isEmpty else {
                state.taken = false
                return nil
            }
            return state.waiting.removeFirst()
        }
        next?.resume()
    }
}

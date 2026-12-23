import Foundation
#if canImport(FoundationNetworking)
import FoundationNetworking
#endif

final class RenewingSession: Sendable {
    static let oldSessionLife: TimeInterval = 600

    private let held: Locked<URLSession?>
    private let make: @Sendable (URLSessionDelegate) -> URLSession

    init(_ session: URLSession) {
        held = Locked(initialState: session)
        make = { _ in session }
    }

    init(make: @escaping @Sendable (URLSessionDelegate) -> URLSession) {
        held = Locked(initialState: nil)
        self.make = make
    }

    var current: URLSession {
        held.withLock { held in
            if let held { return held }
            let made = make(Timeouts(owner: self))
            held = made
            return made
        }
    }

    static func timedOut(_ session: URLSession) {
        (session.delegate as? Timeouts)?.owner?.leave(session)
    }

    private func leave(_ session: URLSession) {
        let left = held.withLock { held in
            guard held === session else { return false }
            held = nil
            return true
        }
        guard left else { return }
        DispatchQueue.global(qos: .utility).asyncAfter(deadline: .now() + Self.oldSessionLife) { session.finishTasksAndInvalidate() }
    }

    private final class Timeouts: NSObject, URLSessionDelegate, @unchecked Sendable {
        private(set) weak var owner: RenewingSession?

        init(owner: RenewingSession) {
            self.owner = owner
        }
    }
}

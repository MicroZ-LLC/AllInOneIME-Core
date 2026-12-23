import Foundation
#if canImport(FoundationNetworking)
import FoundationNetworking
#endif

final class RenewingSession: Sendable {
    static let patience: TimeInterval = 5
    static let oldSessionLife: TimeInterval = 600

    enum Silence: Equatable {
        case timedOut(TimeInterval)
        case cancelled(TimeInterval)
    }

    private struct Held {
        var session: URLSession?
        var timedOut: TimeInterval = 0
        var whenLeft: (@Sendable () -> Void)?
    }

    private let held: Locked<Held>
    private let patience: TimeInterval
    private let isOurs: Bool
    private let make: @Sendable (URLSessionDelegate) -> URLSession

    init(_ session: URLSession) {
        held = Locked(initialState: Held(session: session))
        patience = Self.patience
        isOurs = false
        make = { _ in session }
    }

    init(patience: TimeInterval = RenewingSession.patience, make: @escaping @Sendable (URLSessionDelegate) -> URLSession) {
        held = Locked(initialState: Held())
        self.patience = patience
        isOurs = true
        self.make = make
    }

    deinit {
        guard isOurs, let session = held.withLock({ $0.session }) else { return }
        Self.retire(session)
    }

    var current: URLSession {
        held.withLock { held in
            if let session = held.session { return session }
            let made = make(Owned(by: self))
            held.session = made
            return made
        }
    }

    func whenLeft(_ run: @escaping @Sendable () -> Void) {
        held.withLock { $0.whenLeft = run }
    }

    static func heard(_ session: URLSession) {
        guard let owner = (session.delegate as? Owned)?.owner else { return }
        owner.held.withLock { if $0.session === session { $0.timedOut = 0 } }
    }

    static func silent(_ session: URLSession, _ silence: Silence) {
        (session.delegate as? Owned)?.owner?.silent(session, silence)
    }

    private func silent(_ session: URLSession, _ silence: Silence) {
        let (left, whenLeft) = held.withLock { held -> (Bool, (@Sendable () -> Void)?) in
            guard held.session === session else { return (false, nil) }
            switch silence {
            case let .timedOut(time):
                held.timedOut += time
                guard held.timedOut >= patience else { return (false, nil) }
            case let .cancelled(time):
                guard time >= patience else { return (false, nil) }
            }
            held.session = nil
            held.timedOut = 0
            return (true, held.whenLeft)
        }
        guard left else { return }
        whenLeft?()
        Self.retire(session)
    }

    private static func retire(_ session: URLSession) {
        DispatchQueue.global(qos: .utility).asyncAfter(deadline: .now() + oldSessionLife) { session.finishTasksAndInvalidate() }
    }

    private final class Owned: NSObject, URLSessionDelegate, @unchecked Sendable {
        private(set) weak var owner: RenewingSession?

        init(by owner: RenewingSession) {
            self.owner = owner
        }
    }
}

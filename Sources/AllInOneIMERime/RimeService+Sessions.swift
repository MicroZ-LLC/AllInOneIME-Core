import AllInOneIMECore
import Foundation

extension RimeService {
    struct SessionState {
        var generation = 0
        var lastDuration: TimeInterval = 0
        var lastGeneration: Int?
        var prewarms = false
        var prepared: RimeSession?
        var shuttingDown = false
        var calls = 0
    }

    private static let prewarmQueue = DispatchQueue(label: "AllInOneIME.rimePrewarm", qos: .utility)

    public var generation: Int { sessionState.withLock { $0.generation } }

    var lastSessionDuration: TimeInterval { sessionState.withLock { $0.lastDuration } }

    var isShuttingDown: Bool { sessionState.withLock { $0.shuttingDown } }

    func bumpGeneration() {
        let (stale, requested): (RimeSession?, Int?) = sessionState.withLock { state in
            state.generation += 1
            let previous = state.prepared
            state.prepared = nil
            return (previous, state.prewarms && !state.shuttingDown ? state.generation : nil)
        }
        _ = stale
        if let requested { schedulePrepare(requested) }
    }

    func dropSessions() {
        sessionCreateLock.lock()
        defer { sessionCreateLock.unlock() }
        bumpGeneration()
        api.pointee.cleanup_all_sessions()
    }

    func withLibrimeStartedAgain(_ deploy: () -> Void) {
        guard !isShuttingDown, startLock.try() else { return }
        defer { startLock.unlock() }
        guard !isShuttingDown else { return }
        dropSessions()
        sessionCreateLock.lock()
        Self.trail.step("finalize, initialize")
        api.pointee.finalize()
        api.pointee.initialize(nil)
        sessionCreateLock.unlock()
        deploy()
        Self.trail.step("started")
    }

    func beginShutdown() {
        sessionState.withLock { $0.shuttingDown = true }
    }

    func enterSession(_ generation: Int) -> Bool {
        sessionState.withLock { state in
            guard !state.shuttingDown, generation == state.generation else { return false }
            state.calls += 1
            return true
        }
    }

    func leaveSession() {
        sessionState.withLock { $0.calls -= 1 }
    }

    var sessionCalls: Int { sessionState.withLock { $0.calls } }

    func waitForSessionCreation() {
        sessionCreateLock.lock()
        sessionCreateLock.unlock()
    }

    public func prewarmSession() {
        guard isStarted else { return }
        let requested: Int? = sessionState.withLock { state in
            guard !state.prewarms, !state.shuttingDown else { return nil }
            state.prewarms = true
            return state.generation
        }
        if let requested { schedulePrepare(requested) }
    }

    private func schedulePrepare(_ requested: Int, after delay: TimeInterval = 0) {
        let work = { RimeService.shared.prepareIfNeeded(requested) }
        if delay > 0 {
            Self.prewarmQueue.asyncAfter(deadline: .now() + delay, execute: work)
        } else {
            Self.prewarmQueue.async(execute: work)
        }
    }

    func prepareIfNeeded(_ requested: Int) {
        guard shouldPrepare(requested) else { return }
        guard isReady else { return schedulePrepare(requested, after: 0.05) }
        sessionCreateLock.lock()
        guard shouldPrepare(requested) else { return sessionCreateLock.unlock() }
        guard isReady else {
            sessionCreateLock.unlock()
            return schedulePrepare(requested, after: 0.05)
        }
        let session = createSession(for: requested)
        let dropped: RimeSession? = sessionState.withLock { state in
            guard let session, requested == state.generation, !state.shuttingDown, state.prepared == nil else {
                return session
            }
            state.prepared = session
            return nil
        }
        sessionCreateLock.unlock()
        _ = dropped
    }

    private func shouldPrepare(_ requested: Int) -> Bool {
        sessionState.withLock { state in
            state.prewarms && !state.shuttingDown && requested == state.generation && state.lastGeneration != requested
        }
    }

    public func makeSession() -> RimeSession? {
        guard isReady else { return nil }
        sessionCreateLock.lock()
        defer { sessionCreateLock.unlock() }
        guard isReady else { return nil }
        if let prepared = sessionState.withLock({ state -> RimeSession? in
            let session = state.prepared
            state.prepared = nil
            return session
        }), prepared.isValid {
            return prepared
        }
        return createSession(for: generation)
    }

    public func handBack(_ session: RimeSession) {
        session.clearComposition()
        _ = session.takeCommit()
        session.repeatedPick = RepeatedPick()
        session.learns = true
        guard session.isValid else { return }
        sessionState.withLock { state in
            guard !state.shuttingDown, session.generation == state.generation, state.prepared == nil else { return }
            state.prepared = session
        }
    }

    private func createSession(for requested: Int) -> RimeSession? {
        let start = DispatchTime.now().uptimeNanoseconds
        let session = RimeSession(api: api, generation: requested)
        let duration = Double(DispatchTime.now().uptimeNanoseconds - start) / 1_000_000_000
        sessionState.withLock { state in
            state.lastDuration = duration
            if session != nil { state.lastGeneration = requested }
        }
        Self.log.info(String(format: "librime session creation took %.2f ms (generation %d)", duration * 1000, requested))
        return session
    }

    public func currentSchemaName() -> String? {
        guard let session = makeSession() else { return nil }
        var buffer = [CChar](repeating: 0, count: 256)
        guard api.pointee.get_current_schema(session.id, &buffer, buffer.count - 1) != 0 else { return nil }
        return String(cString: buffer)
    }
}

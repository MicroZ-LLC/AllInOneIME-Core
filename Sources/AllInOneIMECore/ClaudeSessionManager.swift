import Foundation

public protocol ClaudeSessionProcess: AnyObject, Sendable {
    func send(_ line: Data) throws
    func closeInput()
    func terminate()
    func kill()
    var isRunning: Bool { get }
}

extension ClaudeSessionProcess {
    public func closeInput() {}
    public func kill() { terminate() }
    public var isRunning: Bool { false }
}

public protocol ClaudeSessionLauncher: Sendable {
    func start(_ arguments: [String], in directory: URL, output: @escaping @Sendable (Data) -> Void,
               exited: @escaping @Sendable (Int32, String) -> Void) throws -> any ClaudeSessionProcess
    func installed() -> Bool
    func startEnvironment() -> [String: String]
    func resolved() -> Self
}

extension ClaudeSessionLauncher {
    public func installed() -> Bool { true }
    public func startEnvironment() -> [String: String] { ProcessInfo.processInfo.environment }
    public func resolved() -> Self { self }
}

public final class ClaudeSessionManager: @unchecked Sendable {
    public static let idleTimeout: Duration = .seconds(15 * 60)
    public static let firstAnswerTimeout: Duration = .seconds(30)
    public static let answerIdleTimeout: Duration = .seconds(180)
    public static let interruptTimeout: Duration = .seconds(5)
    public static let checkTimeout: Duration = .seconds(15)
    public static let handOffGrace: TimeInterval = 0.5
    public static let recheckInterval: TimeInterval = 60

    public let store: ClaudeSessionStore
    public let backend: any SessionBackend
    private let launcher: any ClaudeSessionLauncher
    private let idleTimeout: Duration
    private let clock: any Clock<Duration>
    private let firstAnswerTimeout: Duration
    private let answerIdleTimeout: Duration
    private let interruptTimeout: Duration
    private let answerClock: any Clock<Duration>
    private let userSettings: @Sendable () -> URL?
    private let uptime: @Sendable () -> TimeInterval
    private let mcp: @Sendable () -> SessionMCP
    private let state = Locked(initialState: State()), requestCount = Locked(initialState: 0)
    private let startsAndStops = Locked(initialState: 0)
    private let kept = Locked<Kept?>(initialState: nil)
    private let locks = ConversationLocks()

    public init(backend: any SessionBackend = ClaudeCodeBackend(), launcher: any ClaudeSessionLauncher, store: ClaudeSessionStore? = nil,
                idleTimeout: Duration = ClaudeSessionManager.idleTimeout, clock: any Clock<Duration> = ContinuousClock(),
                firstAnswerTimeout: Duration = ClaudeSessionManager.firstAnswerTimeout,
                answerIdleTimeout: Duration = ClaudeSessionManager.answerIdleTimeout,
                interruptTimeout: Duration = ClaudeSessionManager.interruptTimeout,
                answerClock: any Clock<Duration> = ContinuousClock(),
                userSettings: @escaping @Sendable () -> URL? = { ClaudeSession.userSettingsFile() },
                uptime: @escaping @Sendable () -> TimeInterval = { ProcessInfo.processInfo.systemUptime },
                mcp: @escaping @Sendable () -> SessionMCP = { .none }) {
        self.backend = backend
        self.launcher = launcher
        self.store = store ?? ClaudeSessionStore(backend)
        self.idleTimeout = idleTimeout
        self.clock = clock
        self.firstAnswerTimeout = firstAnswerTimeout
        self.answerIdleTimeout = answerIdleTimeout
        self.interruptTimeout = interruptTimeout
        self.answerClock = answerClock
        self.userSettings = userSettings
        self.uptime = uptime
        self.mcp = mcp
    }

    private struct Kept {
        var memory: ClaudeSessionStore.Memory
        var known: [Redaction.Hidden] = []
    }

    fileprivate final class Turn: @unchecked Sendable {
        let id: Int
        let owner: String?
        let web: SessionWeb?
        let continues: Bool
        var message: String?, images: [PromptImage] = []
        var continuation: AsyncThrowingStream<SessionReply, Error>.Continuation?
        var ended: Error?
        var placed = false
        var conversation: String?
        var hidden: (numbers: [Redaction.Kind: Int], values: [Redaction.Hidden])?
        var text = ""
        var newConversation = false
        var tokens: Int?
        var restarts = false
        var error: ClaudeSessionError?
        var sent = false
        var done = false
        var retried = false
        var answering = false
        var since: @Sendable () -> Duration = { .zero }
        var watchdog: Task<Void, Never>?
        var attempt = 0

        init(id: Int, owner: String?, web: SessionWeb?, continues: Bool) {
            self.id = id
            self.owner = owner
            self.web = web
            self.continues = continues
        }

        var reply: SessionReply { SessionReply(text: text, newConversation: newConversation, tokens: tokens) }
    }

    private struct Running: @unchecked Sendable {
        var process: any ClaudeSessionProcess
        var driver: any SessionDriver
        var generation: Int
        var resume: Bool
        var conversation: String
        var lock: HeldLock
        var web: SessionWeb
        var started = false
    }

    private struct State {
        var running: Running?
        var retiring: [Int: Running] = [:]
        var prewarmWaiting = false
        var generation = 0
        var turns: [Turn] = []
        var serial = 0
        var idle: Task<Void, Never>?
        var availability = ClaudeSession.Availability.unknown
        var checkedAt: TimeInterval?
        var checking: Task<ClaudeSession.Availability, Never>?
        var signInCheck: SignInCheck?
        var owner: String?
        var asked: Bool?
        var web = SessionWeb.open
        var staleThrough = 0
    }

    private enum Action {
        case send(any ClaudeSessionProcess, Data)
        case yield(AsyncThrowingStream<SessionReply, Error>.Continuation, SessionReply)
        case finish(AsyncThrowingStream<SessionReply, Error>.Continuation, Error?)
        case terminate(any ClaudeSessionProcess, HeldLock?)
        case launch(SessionWeb)
    }

    public var availability: ClaudeSession.Availability {
        get { state.withLock { $0.availability } }
        set {
            let now = uptime()
            state.withLock { ($0.availability, $0.checkedAt) = (newValue, now) }
        }
    }

    public func checkAvailability(force: Bool = false) async -> ClaudeSession.Availability {
        let now = uptime()
        let check = state.withLock { state -> Task<ClaudeSession.Availability, Never>? in
            if let checking = state.checking { return checking }
            if !force, state.availability == .ready || state.checkedAt.map({ now - $0 < Self.recheckInterval }) == true {
                return nil
            }
            let task = Task { [weak self] in await self?.lookAtSignIn() ?? .unknown }
            state.checking = task
            return task
        }
        guard let check else { return availability }
        return await check.value
    }

    private func lookAtSignIn() async -> ClaudeSession.Availability {
        let found = await signInCheck()
        let now = uptime()
        return state.withLock { state in
            if found == .ready, [.signedOut, .notInstalled, .cannotStart].contains(state.availability) {
                state.staleThrough = state.generation
            }
            (state.availability, state.checkedAt, state.checking, state.signInCheck) = (found, now, nil, nil)
            return found
        }
    }

    private func signInCheck() async -> ClaudeSession.Availability {
        if let signedIn = backend.signedIn(environment: launcher.startEnvironment(), home: CorePaths.home) {
            guard launcher.installed() else { return .notInstalled }
            return signedIn ? .ready : .signedOut
        }
        let arguments = authStatusArguments()
        let (backend, launcher, directory, clock) = (backend, launcher, store.directory, answerClock)
        return await withCheckedContinuation { continuation in
            let check = SignInCheck(backend: backend, continuation: continuation)
            state.withLock { $0.signInCheck = check }
            do {
                let process = try launcher.start(arguments, in: directory, output: { check.line($0) },
                                                 exited: { status, _ in check.exited(status) })
                check.started(process)
                for line in backend.availabilityInput { try process.send(line) }
                if backend.availabilityInput.isEmpty { process.closeInput() }
            } catch ClaudeSessionError.notInstalled {
                check.finish(.notInstalled)
                return
            } catch ClaudeSessionError.cannotLaunch {
                check.finish(.cannotStart)
                return
            } catch {
                check.finish(.signedOut)
                return
            }
            check.timeout(Task {
                do { try await clock.sleep(for: Self.checkTimeout) } catch { return }
                check.finish(.signedOut)
            })
        }
    }

    public func answersQuestions(_ config: Config) -> Bool { config.questionSessionAgent == backend.agent }

    public var isRunning: Bool { state.withLock { $0.running != nil } }

    public var requests: Int { requestCount.withLock { $0 } }

    public func prewarm(ifRequestsAre requests: Int? = nil) {
        let actions = state.withLock { state -> [Action] in
            guard state.turns.isEmpty, requests == nil || requests == state.serial else { return [] }
            if asked(&state) { rollOver(&state) }
            let actions = follow(&state, web: .open)
            state.prewarmWaiting = state.running == nil && !state.retiring.isEmpty
            return state.prewarmWaiting ? actions : actions + startPrewarmed(&state)
        }
        perform(actions)
    }

    public final class Request: @unchecked Sendable {
        public let conversation: String?
        public let web: SessionWeb?
        public let continues: Bool
        fileprivate let turn: Turn
        private weak var manager: ClaudeSessionManager?

        fileprivate init(_ turn: Turn, manager: ClaudeSessionManager) {
            (conversation, web, continues) = (turn.owner, turn.web, turn.continues)
            self.turn = turn
            self.manager = manager
        }

        public func answer(_ message: String, images: [PromptImage] = []) -> AsyncThrowingStream<SessionReply, Error> {
            guard let manager else { return AsyncThrowingStream { $0.finish(throwing: CancellationError()) } }
            return manager.answer(turn, message, images)
        }

        public func ask(_ message: String) -> AsyncThrowingStream<String, Error> { ClaudeSessionManager.texts(answer(message)) }

        deinit { manager?.release(turn) }
    }

    public func request(_ conversation: QuestionConversation?) -> Request {
        state.withLock { state in
            state.serial = requestCount.withLock { $0 += 1; return $0 }
            let owner = conversation?.id
            let continues = owner.map { owner in
                state.owner == owner
                    && state.turns.allSatisfy { $0.done || $0.placed || ($0.continues && ($0.owner ?? owner) == owner) }
            } ?? true
            let turn = Turn(id: state.serial, owner: owner, web: conversation?.web, continues: continues)
            state.turns.append(turn)
            if state.turns.first !== turn, state.turns.first?.answering == true { waitAtMost(turn) }
            return Request(turn, manager: self)
        }
    }

    public func ask(_ question: String, in conversation: QuestionConversation?) -> AsyncThrowingStream<String, Error> {
        request(conversation).ask(question)
    }

    fileprivate func answer(_ turn: Turn, _ message: String, _ images: [PromptImage]) -> AsyncThrowingStream<SessionReply, Error> {
        AsyncThrowingStream { continuation in
            let id = turn.id
            continuation.onTermination = { [weak self] termination in
                if case .cancelled = termination { self?.cancel(id) }
            }
            let actions = state.withLock { state -> [Action] in
                guard turn.message == nil else { return [.finish(continuation, CancellationError())] }
                (turn.message, turn.images, turn.continuation) = (message, images, continuation)
                if turn.done { return [.finish(continuation, turn.ended ?? CancellationError())] }
                let actions = pump(&state)
                if !turn.sent, state.turns.first?.answering == true { waitAtMost(turn) }
                return actions
            }
            perform(actions)
        }
    }

    fileprivate func release(_ turn: Turn) {
        let actions = state.withLock { state -> [Action] in
            guard turn.message == nil, !turn.done else { return [] }
            turn.done = true
            turn.watchdog?.cancel()
            state.turns.removeAll { $0 === turn }
            return pump(&state)
        }
        perform(actions)
    }

    public func interrupt() {
        let actions = state.withLock { state -> [Action] in
            guard let turn = state.turns.first, turn.sent, !turn.done else { return [] }
            givenUp(turn)
            return finish(turn, CancellationError()) + interruptAction(&state)
        }
        perform(actions)
    }

    @discardableResult
    public func handOffOnceEnded(program: String, followUp: Bool = false,
                                 open: (_ arguments: [String], _ directory: URL, _ lock: URL) throws -> Void = { _, _, _ in })
        async throws -> (arguments: [String], directory: URL, lock: URL) {
        let (handed, running, before) = try handOver(program: program, followUp: followUp)
        if let running {
            guard await Self.ended(running.process, grace: Self.handOffGrace) else {
                throw SessionHandOffError(reason: .stillRunning, kept: putBack(before))
            }
            running.lock.release()
        }
        do {
            try open(handed.arguments, handed.directory, handed.lock)
        } catch {
            throw SessionHandOffError(reason: .terminal(UIText.describe(error)), kept: putBack(before))
        }
        return handed
    }

    func handOff(program: String, followUp: Bool) throws -> (arguments: [String], directory: URL, lock: URL) {
        let (handed, running, _) = try handOver(program: program, followUp: followUp)
        if let running { perform([.terminate(running.process, running.lock)]) }
        return handed
    }

    private static func ended(_ process: any ClaudeSessionProcess, grace: TimeInterval) async -> Bool {
        process.terminate()
        if await ended(process, within: grace) { return true }
        process.kill()
        return await ended(process, within: 0.5)
    }

    private static func ended(_ process: any ClaudeSessionProcess, within seconds: TimeInterval) async -> Bool {
        let deadline = ContinuousClock.now + .heldSeconds(seconds)
        while process.isRunning {
            guard ContinuousClock.now < deadline else { return false }
            do { try await Task.sleep(for: .milliseconds(20)) } catch { return !process.isRunning }
        }
        return true
    }

    private struct Handed {
        var id: String
        var next: String?
        var resumable: Bool
        var agentSessionID: String?
        var owner: String?
        var asked: Bool?
        var web: SessionWeb
        var kept: Kept
    }

    private func handOver(program: String, followUp: Bool)
        throws -> (handed: (arguments: [String], directory: URL, lock: URL), running: Running?, before: Handed) {
        let (handed, running, before, actions) = try state.withLock {
            state -> ((arguments: [String], id: String), Running?, Handed, [Action]) in
            let id = try store.sessionID()
            let agentSessionID = store.agentSessionID()
            let arguments = backend.terminalArguments(program: program, sessionID: id, agentSessionID: agentSessionID,
                                                      resume: store.resumable, followUp: followUp)
            var before = Handed(id: id, resumable: store.resumable, agentSessionID: agentSessionID, owner: state.owner,
                                asked: state.asked, web: state.web, kept: kept.withLock { load(&$0, id: id) })
            state.idle?.cancel()
            state.idle = nil
            let turns = state.turns
            state.turns = []
            for turn in turns { turn.watchdog?.cancel() }
            let running = state.running
            if let running { state.retiring[running.generation] = running }
            state.running = nil
            rollOver(&state)
            before.next = try? store.sessionID()
            return ((arguments, id), running, before, turns.filter { !$0.done }.flatMap { finish($0, CancellationError()) })
        }
        perform(actions)
        return ((handed.arguments, store.directory, store.lockFile(handed.id)), running, before)
    }

    private func putBack(_ before: Handed) -> Bool {
        let actions = state.withLock { state -> [Action]? in
            guard state.turns.isEmpty, state.owner == nil, state.asked != true,
                  (try? store.sessionID()) == before.next else { return nil }
            store.restore(before.id, resumable: before.resumable, agentSessionID: before.agentSessionID)
            kept.withLock { kept in
                kept = before.kept
                store.save(before.kept.memory)
            }
            (state.owner, state.asked, state.web) = (before.owner, before.asked, before.web)
            guard let running = state.running, running.conversation != before.id else { return [] }
            state.retiring[running.generation] = running
            state.running = nil
            state.idle?.cancel()
            state.idle = nil
            return [.terminate(running.process, running.lock)]
        }
        guard let actions else { return false }
        perform(actions)
        return true
    }

    public func stop() {
        let actions = state.withLock { state -> [Action] in
            state.idle?.cancel()
            state.idle = nil
            state.prewarmWaiting = false
            startsAndStops.withLock { $0 += 1 }
            let turns = state.turns
            state.turns = []
            for turn in turns { turn.watchdog?.cancel() }
            let running = state.running
            if let running { state.retiring[running.generation] = running }
            state.running = nil
            return turns.filter { !$0.done }.flatMap { finish($0, CancellationError()) }
                + (running.map { [.terminate($0.process, $0.lock)] } ?? [])
        }
        perform(actions)
    }

    public static func stop(_ managers: [ClaudeSessionManager], grace: TimeInterval) {
        end(managers.flatMap { $0.end() }, grace: grace)
    }

    private static func end(_ processes: [any ClaudeSessionProcess], grace: TimeInterval) {
        for process in processes { process.terminate() }
        var deadline = Date().addingTimeInterval(grace)
        while Date() < deadline, processes.contains(where: \.isRunning) { Thread.sleep(forTimeInterval: 0.02) }
        for process in processes where process.isRunning { process.kill() }
        deadline = Date().addingTimeInterval(0.2)
        while Date() < deadline, processes.contains(where: \.isRunning) { Thread.sleep(forTimeInterval: 0.02) }
    }

    private func end() -> [any ClaudeSessionProcess] {
        let (processes, check) = state.withLock { state in
            ([state.running?.process].compactMap { $0 } + state.retiring.values.map(\.process), state.signInCheck)
        }
        stop()
        return processes + [check?.end()].compactMap { $0 }
    }

    public func startOver() throws {
        stop()
        try state.withLock { state in
            try kept.withLock { kept in
                kept = nil
                try store.startOver()
            }
            (state.owner, state.asked, state.web) = (nil, false, .open)
        }
    }

    public func authStatusArguments() -> [String] {
        try? store.prepare()
        return backend.availabilityArguments(settings: try? providerSettings())
    }

    public func redacting<T>(_ settings: RedactionSettings, _ body: (inout Redaction?) -> T) -> (redaction: Redaction?, result: T) {
        kept.withLock { kept in
            guard settings.enabled, let id = try? store.sessionID() else {
                var none = Redaction(settings)
                let result = body(&none)
                return (none, result)
            }
            var current = load(&kept, id: id)
            let numbers = Dictionary(uniqueKeysWithValues: current.memory.numbers.compactMap { key, value in
                Redaction.Kind(rawValue: key).map { ($0, value) }
            })
            var redaction = Redaction(settings, known: current.known, numbers: numbers)
            let result = body(&redaction)
            if let redaction {
                current.known = redaction.hidden
                let saved = Dictionary(uniqueKeysWithValues: redaction.numbers.map { ($0.rawValue, $1) })
                if saved != current.memory.numbers {
                    current.memory.numbers = saved
                    store.save(current.memory)
                }
            }
            kept = current
            return (redaction, result)
        }
    }

    public func missing(_ rounds: [QuestionChat.Round]) -> [QuestionChat.Round] {
        guard !rounds.isEmpty else { return [] }
        return kept.withLock { kept in
            guard let id = try? store.sessionID() else { return rounds }
            let answered = Set(load(&kept, id: id).memory.answered)
            return rounds.filter { !answered.contains(Self.turnIdentity($0)) }
        }
    }

    public func redacting<T>(_ settings: RedactionSettings, for request: Request,
                             _ body: (inout Redaction?) -> T) -> (redaction: Redaction?, result: T) {
        let done: (redaction: Redaction?, result: T)
        if request.continues {
            done = redacting(settings, body)
        } else {
            var fresh = Redaction(settings)
            let result = body(&fresh)
            done = (fresh, result)
        }
        if let redaction = done.redaction {
            state.withLock { _ in request.turn.hidden = (redaction.numbers, redaction.hidden) }
        }
        return done
    }

    public func missing(_ rounds: [QuestionChat.Round], for request: Request) -> [QuestionChat.Round] {
        request.continues ? missing(rounds) : rounds
    }

    public func remember(rounds: [QuestionChat.Round], for request: Request) {
        guard let id = state.withLock({ _ in request.turn.conversation }), id == (try? store.sessionID()) else { return }
        remember(rounds: rounds)
    }

    private func keepOnly(_ hidden: (numbers: [Redaction.Kind: Int], values: [Redaction.Hidden])?) {
        kept.withLock { kept in
            guard let id = try? store.sessionID() else { return }
            var current = load(&kept, id: id)
            let numbers = Dictionary(uniqueKeysWithValues: (hidden?.numbers ?? [:]).map { ($0.rawValue, $1) })
            let values = hidden?.values ?? []
            guard numbers != current.memory.numbers || values != current.known else { return }
            (current.memory.numbers, current.known) = (numbers, values)
            store.save(current.memory)
            kept = current
        }
    }

    private static func turnIdentity(_ round: QuestionChat.Round) -> String {
        ClaudeSession.fingerprint(round.question + "\u{1F}" + round.answer)
    }

    public func remember(rounds: [QuestionChat.Round]) {
        let prints = rounds.filter { !$0.answer.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty }.map(Self.turnIdentity)
        guard !prints.isEmpty else { return }
        kept.withLock { kept in
            guard let id = try? store.sessionID() else { return }
            var current = load(&kept, id: id)
            current.memory.answered = current.memory.answered.filter { !prints.contains($0) } + prints
            current.memory.answered = Array(current.memory.answered.suffix(ClaudeSessionStore.Memory.maxAnswered))
            store.save(current.memory)
            kept = current
        }
    }

    private func load(_ kept: inout Kept?, id: String) -> Kept {
        if let current = kept, current.memory.session == id { return current }
        let loaded = Kept(memory: store.memory(of: id))
        kept = loaded
        return loaded
    }

    private func asked(_ state: inout State) -> Bool {
        if let asked = state.asked { return asked }
        let asked = store.resumable || store.agentSessionID() != nil
        state.asked = asked
        return asked
    }

    private func rollOver(_ state: inout State) {
        let id = try? store.startOver()
        (state.owner, state.asked, state.web) = (nil, false, .open)
        if let id { ConversationLock.prune(store.locks, keeping: store.lockFile(id)) }
    }

    private func follow(_ state: inout State, web wanted: SessionWeb) -> [Action] {
        guard let running = state.running, let id = try? store.sessionID() else { return [] }
        let web = backend.effective(wanted) ?? .only([])
        let stale = running.generation <= state.staleThrough
        guard running.conversation != id || running.web != web || stale else { return [] }
        if !stale, running.web == web, running.started, let lines = running.driver.newConversation() {
            state.running?.conversation = id
            running.lock.hold(locks.hold(store.lockFile(id)))
            return lines.map { .send(running.process, $0) }
        }
        state.retiring[running.generation] = running
        state.running = nil
        state.idle?.cancel()
        state.idle = nil
        return [.terminate(running.process, running.lock)]
    }

    private func start(_ state: inout State, web wanted: SessionWeb, _ inputs: LaunchInputs?) throws -> (Running, opening: [Action])? {
        if let running = state.running { return (running, []) }
        guard let web = backend.effective(wanted) else { throw ClaudeSessionError.notWebOnly }
        guard let inputs, (web == .open) == (inputs.mcp != nil) else { return nil }
        let settings = try inputs.settings.get()
        let held = HeldLock()
        do {
            try store.prepare()
            let id = try store.sessionID()
            held.hold(locks.hold(store.lockFile(id)))
            let resume = store.resumable
            state.generation += 1
            let generation = state.generation
            let servers = try inputs.mcp?.get() ?? .none
            let arguments = backend.arguments(sessionID: id, resume: resume, settings: settings, web: web, mcp: servers, directory: store.directory)
            let driver = backend.driver(sessionID: id, agentSessionID: store.agentSessionID(), resume: resume,
                                        directory: store.directory, web: web, mcp: servers)
            let process = try inputs.launcher.start(arguments, in: store.directory, extraEnvironment: backend.environment(for: web),
                                             output: { [weak self] in self?.received($0, generation: generation) },
                                             exited: { [weak self] in
                                                 held.release()
                                                 self?.exited(generation: generation, status: $0, message: $1)
                                             })
            let running = Running(process: process, driver: driver, generation: generation, resume: resume, conversation: id, lock: held, web: web)
            state.running = running
            startsAndStops.withLock { $0 += 1 }
            return (running, driver.opening().map { .send(process, $0) })
        } catch ClaudeSessionError.notInstalled {
            held.release()
            (state.availability, state.checkedAt) = (.notInstalled, uptime())
            throw ClaudeSessionError.notInstalled
        } catch let ClaudeSessionError.cannotLaunch(reason) {
            held.release()
            (state.availability, state.checkedAt) = (.cannotStart, uptime())
            throw ClaudeSessionError.cannotLaunch(reason)
        } catch {
            held.release()
            throw error
        }
    }

    private func pump(_ state: inout State, _ inputs: LaunchInputs? = nil) -> [Action] {
        while let first = state.turns.first, first.done, !first.sent { state.turns.removeFirst() }
        guard state.retiring.isEmpty else {
            waitForStart(&state)
            return []
        }
        guard let turn = state.turns.first, !turn.sent, let message = turn.message else { return [] }
        let web = place(turn, &state)
        let moved = follow(&state, web: web)
        if !state.retiring.isEmpty {
            waitForStart(&state)
            return moved
        }
        let started: (Running, opening: [Action])?
        do {
            started = try start(&state, web: web, inputs)
        } catch {
            let failure = error as? ClaudeSessionError ?? .failed(error.localizedDescription)
            if failure == .notWebOnly {
                state.turns.removeFirst()
                turn.watchdog?.cancel()
                return moved + finish(turn, failure) + pump(&state, inputs)
            }
            let turns = state.turns
            state.turns = []
            for turn in turns { turn.watchdog?.cancel() }
            return moved + turns.filter { !$0.done }.flatMap { finish($0, failure) }
        }
        guard let (running, opening) = started else { return moved + [.launch(web)] }
        state.idle?.cancel()
        state.idle = nil
        turn.sent = true
        state.prewarmWaiting = false
        if let refusal = running.driver.refusal() {
            return moved + opening + handle(.failed(refusal, endsProcess: true), generation: running.generation, &state)
        }
        turn.newConversation = !asked(&state)
        state.asked = true
        watch(turn)
        return moved + opening + running.driver.message(message, images: turn.images).map { .send(running.process, $0) }
    }

    private func place(_ turn: Turn, _ state: inout State) -> SessionWeb {
        if !turn.placed {
            if !turn.continues || (turn.owner != nil && turn.owner != state.owner) {
                if asked(&state) { rollOver(&state) }
                state.owner = turn.owner
                keepOnly(turn.hidden)
            }
            if let web = turn.web { state.web = web }
            turn.conversation = try? store.sessionID()
            turn.placed = true
        }
        return turn.web ?? state.web
    }

    private func finish(_ turn: Turn, _ error: Error?) -> [Action] {
        turn.done = true
        guard let continuation = turn.continuation else {
            turn.ended = error ?? CancellationError()
            return []
        }
        return [.finish(continuation, error)]
    }

    private func mark() -> @Sendable () -> Duration { Self.mark(answerClock) }

    private static func mark<C: Clock<Duration>>(_ clock: C) -> @Sendable () -> Duration {
        let start = clock.now
        return { start.duration(to: clock.now) }
    }

    private func watch(_ turn: Turn) {
        turn.answering = false
        turn.since = mark()
        rewatch(turn)
    }

    private func rewatch(_ turn: Turn) {
        turn.watchdog?.cancel()
        turn.attempt += 1
        let (id, attempt, clock, first) = (turn.id, turn.attempt, answerClock, left(turn))
        turn.watchdog = Task { [weak self] in
            var wait = first
            while true {
                do { try await clock.sleep(for: wait) } catch { return }
                guard let next = self?.overdue(id, attempt: attempt) else { return }
                wait = next
            }
        }
    }

    private func left(_ turn: Turn) -> Duration {
        let limit = !turn.answering ? firstAnswerTimeout : turn.done ? interruptTimeout : answerIdleTimeout
        return limit - turn.since()
    }

    private func givenUp(_ turn: Turn) {
        turn.done = true
        guard turn.answering else { return }
        turn.since = mark()
        rewatch(turn)
    }

    private func overdue(_ id: Int, attempt: Int) -> Duration? {
        var wait: Duration?
        let actions = state.withLock { state -> [Action] in
            guard let turn = state.turns.first, turn.id == id, turn.attempt == attempt, turn.sent,
                  let running = state.running else { return [] }
            let left = left(turn)
            guard left <= .zero else {
                wait = left
                return []
            }
            state.turns.removeFirst()
            state.retiring[running.generation] = running
            state.running = nil
            state.idle?.cancel()
            state.idle = nil
            let failure = turn.done ? [] : finish(turn, ClaudeSessionError.noResponse)
            turn.done = true
            return failure + [.terminate(running.process, running.lock)] + pump(&state)
        }
        perform(actions)
        return wait
    }

    private func waitAtMost(_ turn: Turn, failing failure: ClaudeSessionError = .busy) {
        guard turn.watchdog == nil, !turn.sent, !turn.done else { return }
        turn.attempt += 1
        let (id, attempt, clock, timeout) = (turn.id, turn.attempt, answerClock, firstAnswerTimeout)
        turn.watchdog = Task { [weak self] in
            do { try await clock.sleep(for: timeout) } catch { return }
            self?.waitedTooLong(id, attempt: attempt, failure)
        }
    }

    private func waitForStart(_ state: inout State) {
        for turn in state.turns where turn.message != nil { waitAtMost(turn, failing: .noResponse) }
    }

    private func waitedTooLong(_ id: Int, attempt: Int, _ failure: ClaudeSessionError) {
        let actions = state.withLock { state -> [Action] in
            guard let index = state.turns.firstIndex(where: { $0.id == id }) else { return [] }
            let turn = state.turns[index]
            guard turn.attempt == attempt, !turn.sent, !turn.done else { return [] }
            state.turns.remove(at: index)
            return finish(turn, failure)
        }
        perform(actions)
    }

    private func scheduleIdle(_ state: inout State) {
        state.idle?.cancel()
        guard let generation = state.running?.generation else { return }
        let (clock, timeout) = (clock, idleTimeout)
        state.idle = Task { [weak self] in
            do { try await clock.sleep(for: timeout) } catch { return }
            self?.idleElapsed(generation: generation)
        }
    }

    private func idleElapsed(generation: Int) {
        let actions = state.withLock { state -> [Action] in
            guard let running = state.running, running.generation == generation, state.turns.isEmpty else { return [] }
            state.retiring[running.generation] = running
            state.running = nil
            state.idle = nil
            return [.terminate(running.process, running.lock)]
        }
        perform(actions)
    }

    private func interruptAction(_ state: inout State) -> [Action] {
        guard let running = state.running else { return [] }
        return running.driver.interrupt().map { .send(running.process, $0) }
    }

    private func cancel(_ id: Int) {
        let actions = state.withLock { state -> [Action] in
            guard let index = state.turns.firstIndex(where: { $0.id == id }) else { return [] }
            let turn = state.turns[index]
            guard !turn.done else { return [] }
            guard turn.sent else {
                turn.done = true
                turn.watchdog?.cancel()
                state.turns.remove(at: index)
                return []
            }
            givenUp(turn)
            return interruptAction(&state)
        }
        perform(actions)
    }

    private func received(_ line: Data, generation: Int) {
        let actions = state.withLock { state -> [Action] in
            guard let running = state.running, running.generation == generation else { return [] }
            let (events, replies) = running.driver.received(line)
            let actions = replies.map { .send(running.process, $0) }
                + events.flatMap { handle($0, generation: generation, &state) }
            let said = !events.isEmpty || !replies.isEmpty
            if said, let turn = state.turns.first, turn.sent, turn.answering, !turn.done { turn.since = mark() }
            return actions
        }
        perform(actions)
    }

    private func handle(_ event: ClaudeSession.Event, generation: Int, _ state: inout State) -> [Action] {
        guard let running = state.running, running.generation == generation else { return [] }
        let turn = state.turns.first.flatMap { $0.sent ? $0 : nil }
        switch event {
        case .messageStarted, .text, .apiError, .result, .working:
            if let turn, !turn.answering {
                turn.answering = true
                turn.since = mark()
                if turn.done { rewatch(turn) }
                for waiting in state.turns.dropFirst() { waitAtMost(waiting) }
            }
        default:
            break
        }
        switch event {
        case .started:
            state.running?.started = true
            store.markResumable()
            return []
        case let .sessionID(id):
            let previous = store.agentSessionID()
            store.setAgentSessionID(id)
            if let previous, previous != id {
                forgetAnswers()
                turn?.newConversation = true
            }
            return []
        case let .usage(tokens):
            guard let turn, !turn.done, let continuation = turn.continuation else { return [] }
            turn.tokens = tokens
            return turn.text.isEmpty ? [] : [.yield(continuation, turn.reply)]
        case .permissionRequest, .working, .other:
            return []
        case .compacting:
            guard let turn, !turn.done, turn.text.isEmpty else { return [] }
            givenUp(turn)
            return finish(turn, ClaudeSessionError.compacting) + interruptAction(&state)
        case .messageStarted:
            if let turn, !turn.text.isEmpty { turn.restarts = true }
            return []
        case let .text(text):
            guard let turn, !turn.done, let continuation = turn.continuation else { return [] }
            if turn.restarts { (turn.text, turn.restarts) = ("", false) }
            turn.text += text
            return [.yield(continuation, turn.reply)]
        case let .apiError(code, message):
            turn?.error = ClaudeSessionError.from(code: code, status: nil, message: message)
            return []
        case let .failed(error, endsProcess):
            if error == .signedOut { (state.availability, state.checkedAt) = (.signedOut, uptime()) }
            if error == .notWebOnly { (state.availability, state.checkedAt) = (.cannotStart, uptime()) }
            var actions: [Action] = []
            if let turn {
                state.turns.removeFirst()
                turn.watchdog?.cancel()
                if !turn.done { actions += finish(turn, error) }
                turn.done = true
            }
            if endsProcess {
                state.retiring[running.generation] = running
                state.running = nil
                state.idle?.cancel()
                state.idle = nil
                actions.append(.terminate(running.process, running.lock))
            }
            actions += pump(&state)
            if state.turns.isEmpty { scheduleIdle(&state) }
            return actions
        case let .result(isError, interrupted, text, status):
            guard running.started, let turn else { return [] }
            state.turns.removeFirst()
            turn.watchdog?.cancel()
            var actions: [Action] = []
            if !isError { state.availability = .ready }
            if !turn.done, let continuation = turn.continuation {
                if interrupted {
                    actions.append(.finish(continuation, CancellationError()))
                } else if isError {
                    let ended = ClaudeSessionError.from(code: nil, status: status, message: text)
                    let error = ended == .awsSignInExpired ? ended : turn.error ?? ended
                    if error == .signedOut { (state.availability, state.checkedAt) = (.signedOut, uptime()) }
                    actions.append(.finish(continuation, error))
                } else {
                    if turn.text.isEmpty, !text.isEmpty {
                        turn.text = text
                        actions.append(.yield(continuation, turn.reply))
                    }
                    actions.append(.finish(continuation, nil))
                }
            }
            actions += pump(&state)
            if state.turns.isEmpty { scheduleIdle(&state) }
            return actions
        }
    }

    private func forgetAnswers() {
        kept.withLock { kept in
            guard let id = try? store.sessionID() else { return }
            var current = load(&kept, id: id)
            current.memory.answered = []
            store.save(current.memory)
            kept = current
        }
    }

    private func exited(generation: Int, status: Int32, message: String) {
        let actions = state.withLock { state -> [Action] in
            if state.retiring.removeValue(forKey: generation) != nil {
                let pumped = pump(&state)
                guard state.prewarmWaiting, state.retiring.isEmpty, state.turns.isEmpty else { return pumped }
                return pumped + startPrewarmed(&state)
            }
            guard let running = state.running, running.generation == generation else { return [] }
            state.running = nil
            state.idle?.cancel()
            state.idle = nil
            guard let turn = state.turns.first, turn.sent else { return pump(&state) }
            turn.watchdog?.cancel()
            if !running.started, !turn.retried, !turn.done {
                turn.retried = true
                turn.sent = false
                if backend.retryTogglesResume {
                    store.setResumable(!running.resume)
                    if running.resume { state.asked = false }
                }
                return pump(&state)
            }
            state.turns.removeFirst()
            let error: ClaudeSessionError
            if ClaudeSessionError.isAWSCredentialError(message) {
                error = .awsSignInExpired
            } else if !running.started, turn.retried {
                (state.availability, state.checkedAt) = (.cannotStart, uptime())
                error = .failedToStart(status, message)
            } else {
                error = .exited(status, message)
            }
            let failure = turn.done ? [] : finish(turn, error)
            return failure + pump(&state)
        }
        perform(actions)
    }

    private func perform(_ actions: [Action]) {
        for action in actions {
            switch action {
            case let .send(process, line):
                do { try process.send(line) } catch { process.terminate() }
            case let .yield(continuation, text):
                continuation.yield(text)
            case let .finish(continuation, error?):
                continuation.finish(throwing: error)
            case let .finish(continuation, nil):
                continuation.finish()
            case let .terminate(process, lock):
                process.terminate()
                if !process.isRunning { lock?.release() }
            case let .launch(web):
                perform(launch(web))
            }
        }
    }
}

extension ClaudeSessionManager {
    private struct LaunchInputs {
        var launcher: any ClaudeSessionLauncher
        var mcp: Result<SessionMCP, any Error>?
        var settings: Result<URL?, Error>
    }

    private func providerSettings() throws -> URL? {
        guard backend.usesProviderSettings else { return nil }
        return try userSettings().flatMap { try store.copyProviderSettings(from: $0) }
    }

    private func launch(_ wanted: SessionWeb) -> [Action] {
        let begun = startsAndStops.withLock { $0 }, current = { self.startsAndStops.withLock { $0 } == begun }
        let servers = backend.effective(wanted) == .open ? mcp() : nil, resolved = launcher.resolved(), settings = Result { try providerSettings() }
        return store.writeMCP(backend.mcpFiles(servers ?? .none), while: current) { written in
            let inputs = LaunchInputs(launcher: resolved, mcp: servers.map { found in written.map { found } }, settings: settings)
            return state.withLock { state in
                guard current() else { return [] }
                if state.prewarmWaiting, state.turns.isEmpty, state.retiring.isEmpty { return startPrewarmed(&state, inputs) }
                return pump(&state, inputs)
            }
        }
    }

    private func startPrewarmed(_ state: inout State, _ inputs: LaunchInputs? = nil) -> [Action] {
        state.prewarmWaiting = false
        var actions: [Action] = []
        if state.running == nil {
            let started: (Running, opening: [Action])?
            do { started = try start(&state, web: .open, inputs) } catch { return [] }
            guard let (_, opening) = started else {
                state.prewarmWaiting = true
                return [.launch(.open)]
            }
            actions = opening
        }
        scheduleIdle(&state)
        return actions
    }
}

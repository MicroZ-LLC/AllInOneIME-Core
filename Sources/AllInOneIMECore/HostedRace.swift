import AllInOneIMEText
import Foundation
#if canImport(FoundationNetworking)
import FoundationNetworking
#endif

final class HostedRace: Sendable {
    private enum Ending {
        case failed(any Error)
        case unavailable(HTTPStream.Answer)
        case unauthorized
    }

    private struct Send {
        let origin: String
        let began: TimeInterval
        var task: Task<Void, Never>?
        var ending: Ending?

        var isSilent: Bool {
            guard let ending else { return true }
            if case let .failed(error) = ending { return (error as? URLError)?.code == .timedOut }
            return false
        }
    }

    private struct State {
        var sends: [Send] = []
        var timers: [Task<Void, Never>] = []
        var waiting: CheckedContinuation<HTTPStream.Answer, any Error>?
        var isOver = false
    }

    private enum Step {
        case wait
        case send(to: String)
        case finish(Result<HTTPStream.Answer, any Error>)
    }

    static let maxErrorBody = 64 * 1024

    private let call: HostedCall
    private let request: URLRequest
    private let session: URLSession
    private let routes: HostedRoutes
    private let routing: HostedRouting
    private let id = UUID().uuidString
    private let state = Locked(initialState: State())

    init(_ call: HostedCall, request: URLRequest, session: URLSession, routes: HostedRoutes, routing: HostedRouting) {
        self.call = call
        self.request = request
        self.session = session
        self.routes = routes
        self.routing = routing
    }

    func answer() async throws -> HTTPStream.Answer {
        try await withTaskCancellationHandler {
            try await withCheckedThrowingContinuation { begin($0) }
        } onCancel: {
            finish(.failure(URLError(.cancelled)))
        }
    }

    private func begin(_ continuation: CheckedContinuation<HTTPStream.Answer, any Error>) {
        let begins = state.withLock { state in
            guard !state.isOver else { return false }
            state.waiting = continuation
            return true
        }
        guard begins else { return continuation.resume(throwing: URLError(.cancelled)) }
        send(to: routing.first(of: routes), after: 0)
        if let delay = call.delay { startTimer(delay) { $0.sendAgain() } }
        if request.timeoutInterval > 0 {
            startTimer(request.timeoutInterval + call.grace) { $0.runOut() }
        }
    }

    private func startTimer(_ delay: TimeInterval, _ fire: @escaping @Sendable (HostedRace) -> Void) {
        let sleep = routing.transport.sleep
        let timer = Task {
            guard (try? await sleep(delay)) != nil, !Task.isCancelled else { return }
            fire(self)
        }
        let isOver = state.withLock { state in
            state.timers.append(timer)
            return state.isOver
        }
        if isOver { timer.cancel() }
    }

    private func sendAgain() {
        guard let first = state.withLock({ $0.sends.first?.origin }) else { return }
        send(to: routes.next(after: first), after: 1)
    }

    private func send(to origin: String, after count: Int) {
        let now = routing.transport.uptime()
        let begins = state.withLock { state in
            guard !state.isOver, state.sends.count == count else { return false }
            state.sends.append(Send(origin: origin, began: now))
            return true
        }
        guard begins else { return }
        let (request, transport) = (request(to: origin, isFirst: count == 0), routing.transport)
        let task = Task {
            do {
                try Task.checkCancellation()
                let answer = try await transport.send(request, session, count > 0)
                try await heard(answer, from: count, isMain: origin == HostedService.baseURL)
            } catch {
                ended(.failed(error), count)
            }
        }
        let isOver = state.withLock { state in
            state.sends[count].task = task
            return state.isOver
        }
        if isOver { task.cancel() }
    }

    private func request(to origin: String, isFirst: Bool) -> URLRequest {
        var request = request
        request.url = URL(string: origin + call.path)
        guard call.isMarked else { return request }
        request.setValue(isFirst ? "first" : "second", forHTTPHeaderField: "X-AIO-Attempt")
        request.setValue(id, forHTTPHeaderField: "X-AIO-Request")
        return request
    }

    private func heard(_ answer: HTTPStream.Answer, from index: Int, isMain: Bool) async throws {
        let status = (answer.1 as? HTTPURLResponse)?.statusCode ?? 0
        if !isMain, call.isMarked, (502...504).contains(status) {
            let (body, start) = await answer.0.replaying(Self.maxErrorBody)
            try Task.checkCancellation()
            let kept = (body, answer.1)
            return start.count <= Self.maxErrorBody && Self.isServiceError(start)
                ? won(kept, status, index, isMain) : ended(.unavailable(kept), index)
        }
        if !isMain, call == .me, status == 401 { return ended(.unauthorized, index) }
        won(answer, status, index, isMain)
    }

    private static func isServiceError(_ body: Data) -> Bool {
        let object = try? OutsideJSON.object(with: body) as? [String: Any]
        return (object?["error"] as? [String: Any])?["type"] is String
    }

    private func won(_ answer: HTTPStream.Answer, _ status: Int, _ index: Int, _ isMain: Bool) {
        let now = routing.transport.uptime()
        let ended = finish(.success(answer), winner: index) { [self] sends in
            guard sends.count == 2 else { return }
            let other = sends[1 - index]
            let isGood = status == 200 || status == 402 || (status == 401 && isMain)
            if call.isMarked, isGood, index == 1 || other.ending != nil || now - other.began >= HostedRouting.delay {
                routing.prefer(sends[index].origin)
            }
            if index == 1, other.isSilent { RenewingSession.leave(session) }
        }
        if !ended { answer.0.cancel() }
    }

    private func ended(_ ending: Ending, _ index: Int) {
        let step = state.withLock { state -> Step in
            guard !state.isOver else { return .wait }
            state.sends[index].ending = ending
            if state.sends.count == 1, let next = next(after: state.sends[0].origin, ending) { return .send(to: next) }
            let endings = state.sends.compactMap(\.ending)
            return endings.count == state.sends.count ? .finish(Self.outcome(endings) ?? .failure(Self.unauthorized)) : .wait
        }
        switch step {
        case .wait: return
        case let .send(origin): send(to: origin, after: 1)
        case let .finish(result): finish(result)
        }
    }

    private func next(after origin: String, _ ending: Ending) -> String? {
        switch ending {
        case let .failed(error):
            let next = routes.next(after: origin)
            return call.sendsAgain(after: error) && (call.isMarked || next != origin) ? next : nil
        case .unavailable: return routes.next(after: origin)
        case .unauthorized: return HostedService.baseURL
        }
    }

    private func runOut() {
        let endings = state.withLock { $0.sends.compactMap(\.ending) }
        finish(Self.outcome(endings) ?? .failure(URLError(.timedOut)))
    }

    private static let unauthorized = ProviderError.http(provider: .hosted, status: 401, type: nil, message: "Unauthorized")

    private static func outcome(_ endings: [Ending]) -> Result<HTTPStream.Answer, any Error>? {
        for ending in endings {
            switch ending {
            case let .failed(error): return .failure(error)
            case let .unavailable(answer): return .success(answer)
            case .unauthorized: continue
            }
        }
        return nil
    }

    @discardableResult
    private func finish(
        _ result: Result<HTTPStream.Answer, any Error>, winner: Int? = nil, _ settle: ([Send]) -> Void = { _ in }
    ) -> Bool {
        let ended = state.withLock { state -> State? in
            guard !state.isOver else { return nil }
            defer {
                state.isOver = true
                state.waiting = nil
            }
            return state
        }
        guard let ended else { return false }
        settle(ended.sends)
        let losers = ended.sends.indices.filter { $0 != winner }.compactMap { ended.sends[$0].task }
        for task in ended.timers + losers { task.cancel() }
        ended.waiting?.resume(with: result)
        return true
    }
}

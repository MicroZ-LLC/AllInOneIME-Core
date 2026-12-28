import Foundation
#if canImport(FoundationNetworking)
import FoundationNetworking
#endif
@testable import AllInOneIMECore

struct HostedRoutesReply: Sendable {
    enum Piece: Sendable {
        case text(String)
        case end
        case fails(URLError.Code)
    }

    var headersAfter: TimeInterval?
    var status = 200
    var headers: [String: String] = ["Content-Type": "text/event-stream"]
    var pieces: [(after: TimeInterval, piece: Piece)] = []
    var failure: (after: TimeInterval, code: URLError.Code)?
    var stopsAfterCancel: TimeInterval = 0

    static let never = HostedRoutesReply()

    static func fails(_ code: URLError.Code, after: TimeInterval = 0.2) -> HostedRoutesReply {
        HostedRoutesReply(failure: (after, code))
    }

    static func answers(_ status: Int = 200, _ body: String, after: TimeInterval = 0.3, type: String = "application/json") -> HostedRoutesReply {
        HostedRoutesReply(headersAfter: after, status: status, headers: ["Content-Type": type], pieces: [(after, .text(body)), (after, .end)])
    }

    static func says(_ text: String, after: TimeInterval = 0.3) -> HostedRoutesReply {
        HostedRoutesReply(headersAfter: after, pieces: [(after, .text(line(text) + stop)), (after, .end)])
    }

    static func streams(headersAfter: TimeInterval, _ pieces: [(TimeInterval, Piece)]) -> HostedRoutesReply {
        HostedRoutesReply(headersAfter: headersAfter, pieces: pieces.map { (after: $0.0, piece: $0.1) })
    }

    static func line(_ text: String) -> String { "data: {\"text\":\"\(text)\"}\n\n" }
    static let stop = "data: {\"stop\":\"end_turn\"}\n\n"

    static func serviceError(_ type: String, message: String = "The model request failed") -> String {
        "{\"error\":{\"type\":\"\(type)\",\"message\":\"\(message)\"}}"
    }
}

final class HostedRoutesBody: HTTPChunks {
    private struct State {
        var arrived: [Data] = []
        var ending: Result<Data?, any Error>?
        var waiting: CheckedContinuation<Data?, any Error>?
    }

    private let state = Locked(initialState: State())
    private let clock: HostedRoutesClock
    private let onCancel: @Sendable () -> Void

    init(clock: HostedRoutesClock, onCancel: @escaping @Sendable () -> Void = {}) {
        self.clock = clock
        self.onCancel = onCancel
    }

    deinit { cancel() }

    func arrives(_ data: Data) {
        change { state in
            guard state.ending == nil, !data.isEmpty else { return }
            state.arrived.append(data)
        }
    }

    func ends(_ error: (any Error)? = nil) {
        change { state in
            guard state.ending == nil else { return }
            state.ending = error.map { .failure($0) } ?? .success(nil)
        }
    }

    func cancel() {
        let isOpen = change { state in
            guard state.ending == nil else { return false }
            state.ending = .failure(URLError(.cancelled))
            return true
        }
        if isOpen { onCancel() }
    }

    func next() async throws -> Data? {
        clock.noteActivity()
        return try await withTaskCancellationHandler {
            try await withCheckedThrowingContinuation { continuation in
                change { $0.waiting = continuation }
            }
        } onCancel: {
            cancel()
        }
    }

    @discardableResult
    private func change<Value>(_ body: (inout State) -> Value) -> Value {
        clock.noteActivity()
        let (value, waiting, result) = state.withLock { state in
            let value = body(&state)
            guard let waiting = state.waiting else { return (value, CheckedContinuation<Data?, any Error>?.none, Result<Data?, any Error>.success(nil)) }
            if !state.arrived.isEmpty {
                state.waiting = nil
                return (value, waiting, .success(state.arrived.removeFirst()))
            }
            guard let ending = state.ending else { return (value, nil, .success(nil)) }
            state.waiting = nil
            return (value, waiting, ending)
        }
        waiting?.resume(with: result)
        return value
    }
}

final class HostedRoutesNetwork: Sendable {
    struct Sent: Sendable {
        let at: TimeInterval
        let request: URLRequest
        let isOnNewConnection: Bool
        let session: ObjectIdentifier
        var cancelledAt: TimeInterval?

        var url: String { request.url?.absoluteString ?? "" }
        var host: String { request.url?.host ?? "" }
        var body: String { String(decoding: request.httpBody ?? Data(), as: UTF8.self) }
        func header(_ name: String) -> String? { request.value(forHTTPHeaderField: name) }
    }

    private struct State {
        var sent: [Sent] = []
        var replies: [String: [HostedRoutesReply]] = [:]
    }

    private let state = Locked(initialState: State())
    let clock: HostedRoutesClock

    init(clock: HostedRoutesClock) { self.clock = clock }

    var sent: [Sent] { state.withLock { $0.sent } }

    func reply(_ origin: String, _ replies: HostedRoutesReply...) {
        let host = URL(string: origin)?.host ?? origin
        state.withLock { $0.replies[host] = replies }
    }

    func send(_ request: URLRequest, _ session: URLSession, _ isOnNewConnection: Bool) async throws -> HTTPStream.Answer {
        let (index, reply) = state.withLock { state in
            state.sent.append(Sent(at: clock.now, request: request, isOnNewConnection: isOnNewConnection, session: ObjectIdentifier(session)))
            let host = request.url?.host ?? ""
            let replies = state.replies[host] ?? []
            if replies.count > 1 { state.replies[host]?.removeFirst() }
            return (state.sent.count - 1, replies.first ?? .fails(.cannotFindHost, after: 0))
        }
        clock.noteActivity()
        return try await answer(reply, to: request, index)
    }

    private func cancelled(_ index: Int) {
        state.withLock { state in
            if state.sent[index].cancelledAt == nil { state.sent[index].cancelledAt = clock.now }
        }
        clock.noteActivity()
    }

    private func answer(_ reply: HostedRoutesReply, to request: URLRequest, _ index: Int) async throws -> HTTPStream.Answer {
        let waiting = Locked<(continuation: CheckedContinuation<HTTPStream.Answer, any Error>?, isCancelled: Bool)>(initialState: (nil, false))
        let resume: @Sendable (Result<HTTPStream.Answer, any Error>) -> Void = { result in
            let continuation = waiting.withLock { waiting in
                defer { waiting.continuation = nil }
                return waiting.continuation
            }
            continuation?.resume(with: result)
        }
        let stop: @Sendable () -> Void = { [self] in
            cancelled(index)
            guard reply.stopsAfterCancel > 0 else { return resume(.failure(URLError(.cancelled))) }
            clock.after(reply.stopsAfterCancel) { _ in resume(.failure(URLError(.cancelled))) }
        }
        return try await withTaskCancellationHandler {
            try await withCheckedThrowingContinuation { continuation in
                let isCancelled = waiting.withLock { waiting in
                    waiting.continuation = continuation
                    return waiting.isCancelled
                }
                guard !isCancelled else { return stop() }
                begin(reply, request, index, isOver: { waiting.withLock { $0.continuation == nil || $0.isCancelled } }, resume)
            }
        } onCancel: {
            let isWaiting = waiting.withLock { waiting in
                waiting.isCancelled = true
                return waiting.continuation != nil
            }
            if isWaiting { stop() }
        }
    }

    private func begin(
        _ reply: HostedRoutesReply, _ request: URLRequest, _ index: Int, isOver: @escaping @Sendable () -> Bool,
        _ resume: @escaping @Sendable (Result<HTTPStream.Answer, any Error>) -> Void
    ) {
        let limit = request.timeoutInterval
        guard let headersAfter = reply.headersAfter else {
            let failure = reply.failure ?? (after: limit, code: .timedOut)
            clock.after(min(failure.after, limit)) { _ in
                guard !isOver() else { return }
                resume(.failure(URLError(failure.after <= limit ? failure.code : .timedOut)))
            }
            return
        }
        clock.after(headersAfter) { [self] _ in
            guard !isOver(), let url = request.url,
                  let response = HTTPURLResponse(url: url, statusCode: reply.status, httpVersion: "HTTP/1.1", headerFields: reply.headers)
            else { return }
            let body = HostedRoutesBody(clock: clock) { [weak self] in self?.cancelled(index) }
            schedule(reply, headersAfter, limit, on: body)
            resume(.success((HTTPStream.Body(reader: body), response)))
        }
    }

    private func schedule(_ reply: HostedRoutesReply, _ headersAfter: TimeInterval, _ limit: TimeInterval, on body: HostedRoutesBody) {
        var isEnded = false
        for (after, piece) in reply.pieces {
            if case .text = piece {} else { isEnded = true }
            clock.after(after - headersAfter) { [weak body] _ in
                switch piece {
                case let .text(text): body?.arrives(Data(text.utf8))
                case .end: body?.ends()
                case let .fails(code): body?.ends(URLError(code))
                }
            }
        }
        guard !isEnded else { return }
        clock.after((reply.pieces.last?.after ?? headersAfter) - headersAfter + limit) { [weak body] _ in body?.ends(URLError(.timedOut)) }
    }
}

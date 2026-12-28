import Foundation
#if canImport(FoundationNetworking)
import FoundationNetworking
#endif

public enum HTTPStream {
    public static func bytes(
        for request: URLRequest, session: URLSession,
        redirect: (@Sendable (URLRequest) -> URLRequest?)? = nil,
        refusesAuthentication: Bool = false
    ) async throws -> (Body, URLResponse) {
        let prepared = prepare(request, session: session, redirect: redirect, refusesAuthentication: refusesAuthentication)
        prepared.start()
        return try await prepared.response()
    }

    static func data(
        for request: URLRequest, session: URLSession,
        redirect: (@Sendable (URLRequest) -> URLRequest?)? = nil
    ) async throws -> (Data, URLResponse) {
        #if canImport(Darwin)
        return try await session.data(for: request, delegate: redirect.map(Redirects.init))
        #else
        let (body, response) = try await bytes(for: request, session: session, redirect: redirect)
        var data = Data()
        while let chunk = try await body.reader.next() { data.append(chunk) }
        return (data, response)
        #endif
    }

    #if canImport(Darwin)
    private final class Redirects: NSObject, URLSessionTaskDelegate, Sendable {
        let redirect: @Sendable (URLRequest) -> URLRequest?

        init(redirect: @escaping @Sendable (URLRequest) -> URLRequest?) {
            self.redirect = redirect
        }

        func urlSession(
            _ session: URLSession, task: URLSessionTask, willPerformHTTPRedirection response: HTTPURLResponse,
            newRequest request: URLRequest
        ) async -> URLRequest? {
            redirect(request)
        }
    }
    #endif

    static func prepare(
        _ request: URLRequest, session: URLSession, redirect: (@Sendable (URLRequest) -> URLRequest?)? = nil,
        refusesAuthentication: Bool = false
    ) -> Prepared {
        let receiver = Receiver(redirect: redirect, refusesAuthentication: refusesAuthentication)
        #if canImport(Darwin)
        let task = session.dataTask(with: request)
        task.delegate = receiver
        return Prepared(receiver: receiver, task: task)
        #else
        let own = URLSession(configuration: configuration(of: session, for: request), delegate: receiver, delegateQueue: nil)
        return Prepared(receiver: receiver, task: own.dataTask(with: request), own: own)
        #endif
    }

    #if !canImport(Darwin)
    static let unsetTimeout: TimeInterval = 60

    static func configuration(of session: URLSession, for request: URLRequest) -> URLSessionConfiguration {
        guard request.timeoutInterval > 0, request.timeoutInterval != unsetTimeout,
            let own = session.configuration.copy() as? URLSessionConfiguration
        else { return session.configuration }
        own.timeoutIntervalForRequest = request.timeoutInterval.rounded(.up)
        return own
    }
    #endif

    final class Prepared: @unchecked Sendable {
        private let receiver: Receiver
        private let task: URLSessionDataTask
        #if !canImport(Darwin)
        private let own: URLSession
        #endif
        private let started = Locked(initialState: false)

        #if canImport(Darwin)
        init(receiver: Receiver, task: URLSessionDataTask) {
            self.receiver = receiver
            self.task = task
        }
        #else
        init(receiver: Receiver, task: URLSessionDataTask, own: URLSession) {
            self.receiver = receiver
            self.task = task
            self.own = own
        }
        #endif

        deinit {
            guard !started.withLock({ $0 }) else { return }
            #if canImport(Darwin)
            task.cancel()
            #else
            own.invalidateAndCancel()
            #endif
        }

        func start() {
            started.withLock { $0 = true }
            receiver.started()
            task.resume()
            #if !canImport(Darwin)
            own.finishTasksAndInvalidate()
            #endif
        }

        func response() async throws -> (Body, URLResponse) {
            #if canImport(Darwin)
            let body = Body(reader: Reader(receiver: receiver, task: task))
            #else
            let body = Body(reader: Reader(receiver: receiver, task: task, delegateQueue: own.delegateQueue))
            #endif
            let response = try await withTaskCancellationHandler {
                try await receiver.response()
            } onCancel: {
                body.reader.cancel()
            }
            return (body, response)
        }
    }

    public struct Body: AsyncSequence, Sendable {
        public typealias Element = UInt8
        let reader: any HTTPChunks

        public struct AsyncIterator: AsyncIteratorProtocol {
            private let reader: any HTTPChunks
            private var chunk = Data()
            private var index = 0

            fileprivate init(reader: any HTTPChunks) {
                self.reader = reader
            }

            public mutating func next() async throws -> UInt8? {
                if index < chunk.endIndex {
                    defer { index += 1 }
                    return chunk[index]
                }
                guard let next = try await reader.next() else { return nil }
                chunk = next
                index = chunk.startIndex + 1
                return chunk[chunk.startIndex]
            }
        }

        public func makeAsyncIterator() -> AsyncIterator {
            AsyncIterator(reader: reader)
        }

        func cancel() {
            reader.cancel()
        }

        public var lines: Lines<Body> { Lines(self) }
    }

    public struct Lines<Base: AsyncSequence>: AsyncSequence where Base.Element == UInt8 {
        public typealias Element = String
        let base: Base

        public init(_ base: Base) {
            self.base = base
        }

        public struct AsyncIterator: AsyncIteratorProtocol {
            var bytes: Base.AsyncIterator
            var buffer: [UInt8] = []
            var leftover: UInt8?

            public var partial: String? { buffer.isEmpty ? nil : String(decoding: buffer, as: UTF8.self) }

            public mutating func next() async throws -> String? {
                while let first = try await nextByte() {
                    switch first {
                    case 0x0D:
                        let line = take()
                        guard let next = try await bytes.next() else { return line }
                        if next != 0x0A { leftover = next }
                        if let line { return line }
                    case 0x0A...0x0C:
                        if let line = take() { return line }
                    case 0xC2:
                        guard let next = try await bytes.next() else {
                            buffer.append(first)
                            return take()
                        }
                        guard next == 0x85 else {
                            buffer += [first, next]
                            continue
                        }
                        if let line = take() { return line }
                    case 0xE2:
                        guard let next = try await bytes.next() else {
                            buffer.append(first)
                            return take()
                        }
                        guard next == 0x80 else {
                            buffer += [first, next]
                            continue
                        }
                        guard let last = try await bytes.next() else {
                            buffer += [first, next]
                            return take()
                        }
                        guard last == 0xA8 || last == 0xA9 else {
                            buffer += [first, next, last]
                            continue
                        }
                        if let line = take() { return line }
                    default:
                        buffer.append(first)
                    }
                }
                return take()
            }

            private mutating func nextByte() async throws -> UInt8? {
                if let byte = leftover {
                    leftover = nil
                    return byte
                }
                return try await bytes.next()
            }

            private mutating func take() -> String? {
                defer { buffer.removeAll(keepingCapacity: true) }
                return buffer.isEmpty ? nil : String(decoding: buffer, as: UTF8.self)
            }
        }

        public func makeAsyncIterator() -> AsyncIterator {
            AsyncIterator(bytes: base.makeAsyncIterator())
        }
    }

    fileprivate final class Reader: HTTPChunks, @unchecked Sendable {
        let receiver: Receiver
        let task: URLSessionDataTask
        let delegateQueue: OperationQueue?

        init(receiver: Receiver, task: URLSessionDataTask, delegateQueue: OperationQueue? = nil) {
            self.receiver = receiver
            self.task = task
            self.delegateQueue = delegateQueue
        }

        deinit {
            cancel()
        }

        func next() async throws -> Data? {
            try await withTaskCancellationHandler {
                try await receiver.next()
            } onCancel: {
                cancel()
            }
        }

        func cancel() {
            task.cancel(on: delegateQueue) { [receiver] in receiver.isDone }
        }
    }

    final class Receiver: NSObject, URLSessionDataDelegate, @unchecked Sendable {
        private struct State {
            var response: URLResponse?
            var data = Data()
            var done = false
            var error: Error?
            var heard: TimeInterval?
            var waiting: CheckedContinuation<Void, Never>?
        }

        private let state = Locked(initialState: State())
        private let redirect: (@Sendable (URLRequest) -> URLRequest?)?
        private let refusesAuthentication: Bool

        init(redirect: (@Sendable (URLRequest) -> URLRequest?)?, refusesAuthentication: Bool) {
            self.redirect = redirect
            self.refusesAuthentication = refusesAuthentication
        }

        var isDone: Bool { state.withLock { $0.done } }

        func started() {
            state.withLock { $0.heard = ProcessInfo.processInfo.systemUptime }
        }

        func response() async throws -> URLResponse {
            while true {
                let (response, error, done) = state.withLock { ($0.response, $0.error, $0.done) }
                if let response { return response }
                if let error { throw error }
                if done { throw URLError(.badServerResponse) }
                await wait { $0.response != nil || $0.done }
            }
        }

        func next() async throws -> Data? {
            while true {
                let next: Result<Data?, Error>? = state.withLock { state in
                    if !state.data.isEmpty {
                        defer { state.data = Data() }
                        return .success(state.data)
                    }
                    if let error = state.error { return .failure(error) }
                    return state.done ? .success(nil) : nil
                }
                if let next { return try next.get() }
                await wait { !$0.data.isEmpty || $0.done }
            }
        }

        private func wait(until ready: (State) -> Bool) async {
            await withCheckedContinuation { (continuation: CheckedContinuation<Void, Never>) in
                let now = state.withLock { state in
                    if ready(state) { return true }
                    state.waiting = continuation
                    return false
                }
                if now { continuation.resume() }
            }
        }

        private func update(_ change: (inout State) -> Void) {
            let waiting = state.withLock { state in
                change(&state)
                defer { state.waiting = nil }
                return state.waiting
            }
            waiting?.resume()
        }

        func urlSession(
            _ session: URLSession, dataTask: URLSessionDataTask, didReceive response: URLResponse,
            completionHandler: @escaping @Sendable (URLSession.ResponseDisposition) -> Void
        ) {
            hear(on: session) { $0.response = response }
            completionHandler(.allow)
        }

        func urlSession(_ session: URLSession, dataTask: URLSessionDataTask, didReceive data: Data) {
            hear(on: session) { $0.data.append(data) }
        }

        private func hear(on session: URLSession, _ change: (inout State) -> Void) {
            RenewingSession.heard(session)
            update {
                change(&$0)
                $0.heard = ProcessInfo.processInfo.systemUptime
            }
        }

        private func silence(of task: URLSessionTask, endedBy error: Error?) -> RenewingSession.Silence? {
            switch (error as? URLError)?.code {
            case .timedOut?: return .timedOut(task.originalRequest?.timeoutInterval ?? RenewingSession.patience)
            case .cancelled?: return state.withLock { $0.heard }.map { .cancelled(ProcessInfo.processInfo.systemUptime - $0) }
            default: return nil
            }
        }

        func urlSession(
            _ session: URLSession, task: URLSessionTask, willPerformHTTPRedirection response: HTTPURLResponse,
            newRequest request: URLRequest, completionHandler: @escaping @Sendable (URLRequest?) -> Void
        ) {
            completionHandler(redirect.map { $0(request) } ?? request)
        }

        #if canImport(Darwin)
        func urlSession(
            _ session: URLSession, task: URLSessionTask, didReceive challenge: URLAuthenticationChallenge,
            completionHandler: @escaping @Sendable (URLSession.AuthChallengeDisposition, URLCredential?) -> Void
        ) {
            let serverTrust = challenge.protectionSpace.authenticationMethod == NSURLAuthenticationMethodServerTrust
            completionHandler(refusesAuthentication && !serverTrust ? .cancelAuthenticationChallenge : .performDefaultHandling, nil)
        }
        #endif

        func urlSession(_ session: URLSession, task: URLSessionTask, didCompleteWithError error: Error?) {
            if let silence = silence(of: task, endedBy: error) { RenewingSession.silent(session, silence) }
            update {
                $0.done = true
                $0.error = error
            }
        }
    }
}

extension URLSessionTask {
    func cancel(on delegateQueue: OperationQueue?, unless isDone: @escaping @Sendable () -> Bool) {
        guard let delegateQueue else {
            if !isDone() { cancel() }
            return
        }
        delegateQueue.addOperation { [self] in
            guard !isDone() else { return }
            cancel()
            let deadline = Date().addingTimeInterval(30)
            // swiftlint:disable:next blocking_call - the session's own delegate queue, never the main thread
            while error == nil, state != .completed, Date() < deadline { Thread.sleep(forTimeInterval: 0.0005) }
        }
    }
}

extension HTTPStream.Lines: Sendable where Base: Sendable {}

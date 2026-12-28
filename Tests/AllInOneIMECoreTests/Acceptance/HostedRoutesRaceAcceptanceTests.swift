import AllInOneIMETestSupport
import Foundation
#if canImport(FoundationNetworking)
import FoundationNetworking
#endif
import Testing
@testable import AllInOneIMECore

@Suite("Hosted routes: two things at the same moment")
struct HostedRoutesRaceAcceptanceTests {
    final class Gates: Sendable {
        struct State {
            var sends: [CheckedContinuation<HTTPStream.Answer, any Error>] = []
            var timer: CheckedContinuation<Void, any Error>?
            var timerIsOver = false
            var sent = 0
            var bodies: [Body] = []
        }

        final class Body: HTTPChunks {
            let isCancelled = Locked(initialState: false)
            func next() async throws -> Data? { nil }
            func cancel() { isCancelled.withLock { $0 = true } }
        }

        let state = Locked(initialState: State())

        func sleep(_ delay: TimeInterval) async throws {
            guard delay == 5 else { return try await Task.sleep(for: .seconds(3600)) }
            try await withTaskCancellationHandler {
                try await withCheckedThrowingContinuation { continuation in
                    let isOver = state.withLock { state in
                        if !state.timerIsOver { state.timer = continuation }
                        return state.timerIsOver
                    }
                    if isOver { continuation.resume(throwing: CancellationError()) }
                }
            } onCancel: {
                endTimer(.failure(CancellationError()))
            }
        }

        func endTimer(_ result: Result<Void, any Error>) {
            let timer = state.withLock { state in
                state.timerIsOver = true
                defer { state.timer = nil }
                return state.timer
            }
            timer?.resume(with: result)
        }

        func send() async throws -> HTTPStream.Answer {
            try await withCheckedThrowingContinuation { continuation in
                state.withLock { state in
                    state.sent += 1
                    state.sends.append(continuation)
                }
            }
        }

        func finish(_ index: Int, _ error: URLError.Code? = nil) throws {
            let continuation = state.withLock { $0.sends[index] }
            if let error { return continuation.resume(throwing: URLError(error)) }
            let url = try #require(URL(string: HostedRoutesRig.main))
            let response = try #require(HTTPURLResponse(url: url, statusCode: 200, httpVersion: "HTTP/1.1", headerFields: ["Answer": "\(index)"]))
            let body = Body()
            state.withLock { $0.bodies.append(body) }
            continuation.resume(returning: (HTTPStream.Body(reader: body), response))
        }

        func open() throws -> Task<String, any Error> {
            let routing = HostedRouting(transport: HostedTransport(
                send: { [self] _, _, _ in try await send() }, sleep: { [self] in try await sleep($0) }, uptime: { 0 }))
            let open = routing.opener(.chat, baseURL: HostedService.baseURL)
            let request = URLRequest(url: try #require(URL(string: HostedService.baseURL + "/chat")), timeoutInterval: 15)
            return Task {
                let (_, response) = try await open(request, .shared)
                return (response as? HTTPURLResponse)?.value(forHTTPHeaderField: "Answer") ?? ""
            }
        }

        func waits(sends: Int, timer: Bool) async -> Bool {
            let deadline = Date().addingTimeInterval(20)
            while !state.withLock({ $0.sends.count == sends && ($0.timer != nil) == timer }) {
                guard Date() < deadline else { return false }
                await Task.yield()
            }
            return true
        }

        func fired() async throws -> Bool {
            guard await waits(sends: 1, timer: true) else { return false }
            endTimer(.success(()))
            return await waits(sends: 2, timer: false)
        }
    }

    static func atOnce(_ first: @escaping @Sendable () throws -> Void, _ second: @escaping @Sendable () throws -> Void) async throws {
        try await withThrowingTaskGroup(of: Void.self) { group in
            for work in Bool.random() ? [first, second] : [second, first] { group.addTask { try work() } }
            try await group.waitForAll()
        }
    }

    static func runs(_ count: Int, _ run: @escaping @Sendable () async throws -> Void) async throws {
        try await withThrowingTaskGroup(of: Void.self) { group in
            for index in 0..<count {
                if index >= 16 { try await group.next() }
                group.addTask { try await run() }
            }
            try await group.waitForAll()
        }
    }

    @Test func twoAnswersAtOnceHaveOneWinner() async throws {
        try await Self.runs(1000) {
            let gates = Gates(), call = try gates.open()
            try #require(try await gates.fired())
            try await Self.atOnce({ try gates.finish(0) }, { try gates.finish(1) })
            #expect(["0", "1"].contains(try await call.value))
            let cancelled = { gates.state.withLock { $0.bodies }.filter { $0.isCancelled.withLock { $0 } }.count }
            #expect(await Timing.eventually { cancelled() == 1 })
            #expect(gates.state.withLock { $0.sent } == 2)
        }
    }

    @Test func theTimerAndAFailureAtOnceStartOneSend() async throws {
        try await Self.runs(500) {
            let gates = Gates(), call = try gates.open()
            try #require(await gates.waits(sends: 1, timer: true))
            try await Self.atOnce({ gates.endTimer(.success(())) }, { try gates.finish(0, .networkConnectionLost) })
            try #require(await gates.waits(sends: 2, timer: false))
            try gates.finish(1)
            #expect(try await call.value == "1")
            #expect(gates.state.withLock { $0.sent } == 2)
        }
    }

    @Test func aCancelAndTwoAnswersAtOnceEndTheCallOnce() async throws {
        try await Self.runs(500) {
            let gates = Gates(), call = try gates.open()
            try #require(try await gates.fired())
            try await Self.atOnce({ call.cancel() }, { try gates.finish(0) })
            try gates.finish(1)
            let result = await call.result
            if case let .success(winner) = result { #expect(winner == "0" || winner == "1") }
            if case let .failure(error) = result { #expect((error as? URLError)?.code == .cancelled || error is CancellationError) }
            #expect(gates.state.withLock { $0.sent } == 2)
        }
    }

    @Test(arguments: [false, true])
    func aCancelAtThatMomentStartsNoSecondSend(asTheTimeRunsOut: Bool) async throws {
        let runs = 1000, checkAndSendApart = runs / 100
        let begunAfterTheCancel = Locked(initialState: 0)
        for _ in 0..<runs {
            let gates = Gates()
            let routing = HostedRouting(transport: HostedTransport(
                send: { _, _, isSecond in
                    guard isSecond else { return try await gates.send() }
                    if Task.isCancelled { begunAfterTheCancel.withLock { $0 += 1 } }
                    throw URLError(.timedOut)
                },
                sleep: { try await gates.sleep($0) }, uptime: { 0 }))
            let open = routing.opener(.chat, baseURL: HostedService.baseURL)
            let request = URLRequest(url: try #require(URL(string: HostedService.baseURL + "/chat")), timeoutInterval: 15)
            let call = Task { _ = try await open(request, .shared) }
            try #require(await gates.waits(sends: 1, timer: true))
            try await Self.atOnce({ call.cancel() }, {
                if asTheTimeRunsOut { gates.endTimer(.success(())) } else { try gates.finish(0, .networkConnectionLost) }
            })
            _ = await call.result
            if asTheTimeRunsOut { try gates.finish(0, .cancelled) }
        }
        try await Task.sleep(for: .milliseconds(100))
        #expect(begunAfterTheCancel.withLock { $0 } <= checkAndSendApart)
    }

    @Test func aCancelAsTheTimeRunsOutLeavesNothingOpen() async throws {
        for _ in 0..<20 {
            let rig = await HostedRoutesRig()
            rig.network.reply(HostedRoutesRig.main, .never)
            rig.network.reply(HostedRoutesRig.japan, .never)
            let call = rig.chat()
            await rig.clock.advance(to: 4.9)
            rig.clock.after(0.1) { _ in call.cancel() }
            await rig.clock.advance(to: 60)
            #expect(rig.sent.count <= 2 && rig.cancels.allSatisfy { $0 == 5 })
            #expect(call.endedAt == 5 && call.texts.isEmpty)
        }
    }
}

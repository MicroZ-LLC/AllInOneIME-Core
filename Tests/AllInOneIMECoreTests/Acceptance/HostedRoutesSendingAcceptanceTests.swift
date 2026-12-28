import Foundation
#if canImport(FoundationNetworking)
import FoundationNetworking
#endif
import Testing
@testable import AllInOneIMECore

@Suite("Hosted routes: a call and its second send")
struct HostedRoutesSendingAcceptanceTests {
    static let main = HostedRoutesRig.main, japan = HostedRoutesRig.japan, third = HostedRoutesRig.third
    static let failuresBeforeAnAnswer: [URLError.Code] = [
        .timedOut, .cannotConnectToHost, .networkConnectionLost, .dnsLookupFailed, .secureConnectionFailed, .cannotFindHost,
        .notConnectedToInternet,
    ]
    static let page = "<html><body>Bad gateway</body></html>"

    @Test(arguments: [HostedService.Path.chat, .complete])
    func anAnswerInTimeIsSentOnce(path: HostedService.Path) async {
        let rig = await HostedRoutesRig()
        rig.network.reply(Self.main, .streams(headersAfter: 3.9, [(6, .text(HostedRoutesReply.line("hello"))), (6.1, .text(HostedRoutesReply.stop)), (6.1, .end)]))
        let call = rig.chat(path)
        await rig.clock.advance(to: 60)
        #expect(rig.hosts == [Self.main])
        #expect(call.text == "hello" && call.error == nil)
        #expect(rig.cancels == [nil])
    }

    @Test func headersJustInTimeStopTheSecondSend() async {
        let rig = await HostedRoutesRig()
        rig.network.reply(Self.main, .streams(headersAfter: 4.9, [(7, .text(HostedRoutesReply.line("late") + HostedRoutesReply.stop)), (7, .end)]))
        let call = rig.chat()
        await rig.clock.advance(to: 60)
        #expect(rig.times == [0])
        #expect(call.texts.map(\.at) == [7] && call.text == "late")
    }

    @Test(arguments: [[HostedRoutesRig.main, HostedRoutesRig.japan], [HostedRoutesRig.japan, HostedRoutesRig.main], [HostedRoutesRig.main]])
    func afterFiveSilentSecondsTheNextRouteIsAsked(origins: [String]) async throws {
        let rig = await HostedRoutesRig(origins)
        let first = origins[0], second = origins.count > 1 ? origins[1] : origins[0]
        if first == second {
            rig.network.reply(first, .never, .says("second"))
        } else {
            rig.network.reply(first, .never)
            rig.network.reply(second, .says("second"))
        }
        let call = rig.chat()
        await rig.clock.advance(to: 4.99)
        #expect(rig.hosts == [first])
        await rig.clock.advance(to: 5.2)
        #expect(rig.hosts == [first, second])
        #expect(rig.times == [0, 5])
        #expect(rig.cancels == [nil, nil])
        await rig.clock.advance(to: 60)
        #expect(call.texts.map(\.at) == [5.3] && call.text == "second" && call.error == nil)
        #expect(rig.sent.count == 2)
        #expect(rig.cancels == [5.3, nil])
        #expect(rig.sent[1].isOnNewConnection)
    }

    @Test func bothSendsAreTheSameRequest() async throws {
        let rig = await HostedRoutesRig()
        rig.network.reply(Self.main, .never)
        rig.network.reply(Self.japan, .says("second"))
        _ = rig.chat(timeout: 20)
        await rig.clock.advance(to: 6)
        try #require(rig.sent.count == 2)
        let (first, second) = (rig.sent[0], rig.sent[1])
        #expect(first.url == Self.main + "/chat" && second.url == Self.japan + "/chat")
        #expect(first.request.httpMethod == "POST" && second.request.httpMethod == "POST")
        #expect(first.request.httpBody == second.request.httpBody && first.body.contains(HostedRoutesRig.typed))
        #expect(first.request.timeoutInterval == 20 && second.request.timeoutInterval == 20)
        #expect(first.header("X-AIO-Attempt") == "first" && second.header("X-AIO-Attempt") == "second")
        #expect(first.header("X-AIO-Request") == second.header("X-AIO-Request"))
        #expect(UUID(uuidString: first.header("X-AIO-Request") ?? "") != nil)
        for sent in rig.sent {
            let headers = (sent.request.allHTTPHeaderFields ?? [:]).filter { !["x-aio-attempt", "x-aio-request"].contains($0.key.lowercased()) }
            #expect(headers == ["Content-Type": "application/json", "Accept": "text/event-stream", "Authorization": "Bearer " + HostedRoutesRig.token])
        }
    }

    @Test func eachCallHasItsOwnRequestID() async {
        let rig = await HostedRoutesRig([Self.main])
        rig.network.reply(Self.main, .says("hello"))
        for path in [HostedService.Path.chat, .complete, .chat] {
            _ = rig.chat(path)
            await rig.clock.advance(to: rig.clock.now + 1)
        }
        #expect(rig.sent.map { $0.header("X-AIO-Attempt") } == ["first", "first", "first"])
        #expect(Set(rig.sent.compactMap { $0.header("X-AIO-Request") }).count == 3)
    }

    @Test(arguments: [4.0, 15])
    func aSilentCompletionIsNotSentAgainBeforeItFails(timeout: TimeInterval) async {
        let rig = await HostedRoutesRig()
        rig.network.reply(Self.main, .never)
        rig.network.reply(Self.japan, .never)
        let call = rig.chat(.complete, timeout: timeout)
        await rig.clock.advance(to: timeout - 0.01)
        #expect(rig.times == [0])
        await rig.clock.advance(to: 60)
        #expect(rig.times == [0, timeout])
        #expect(call.endedAt == timeout + 1.5 && call.urlError == .timedOut)
        #expect(rig.cancels == [nil, timeout + 1.5])
    }

    @Test(arguments: failuresBeforeAnAnswer, [HostedService.Path.chat, .complete])
    func aTransportFailureAsksTheNextRouteAtOnce(code: URLError.Code, path: HostedService.Path) async {
        let rig = await HostedRoutesRig()
        rig.network.reply(Self.main, .fails(code, after: 0.2))
        rig.network.reply(Self.japan, .says("second", after: 5.5))
        let call = rig.chat(path, timeout: 15)
        await rig.clock.advance(to: 60)
        #expect(rig.hosts == [Self.main, Self.japan])
        #expect(rig.times == [0, 0.2])
        #expect(call.text == "second" && call.error == nil)
    }

    @Test(arguments: [URLError.Code.cancelled, .badURL, .unsupportedURL, .userAuthenticationRequired])
    func anotherFailureIsNotSentAgain(code: URLError.Code) async {
        let rig = await HostedRoutesRig()
        rig.network.reply(Self.main, .fails(code, after: 0.2))
        let call = rig.chat()
        await rig.clock.advance(to: 60)
        #expect(rig.sent.count == 1)
        #expect(call.urlError == code && call.endedAt == 0.2)
    }

    @Test func aFailureAsTheTimeRunsOutIsSentAgainOnce() async {
        let rig = await HostedRoutesRig()
        rig.network.reply(Self.main, .fails(.networkConnectionLost, after: 5))
        rig.network.reply(Self.japan, .says("second"))
        let call = rig.chat()
        await rig.clock.advance(to: 60)
        #expect(rig.times == [0, 5])
        #expect(call.text == "second")
    }

    @Test func neverMoreThanTwoSends() async {
        let rig = await HostedRoutesRig([Self.main, Self.japan, Self.third])
        rig.network.reply(Self.main, .fails(.cannotConnectToHost, after: 0.1))
        rig.network.reply(Self.japan, .fails(.timedOut, after: 0.1))
        rig.network.reply(Self.third, .says("third"))
        let call = rig.chat()
        await rig.clock.advance(to: 60)
        #expect(rig.hosts == [Self.main, Self.japan])
        #expect(call.urlError == .cannotConnectToHost && call.endedAt == 0.2)
    }

    @Test func whenBothFailTheFirstSendsErrorIsThrown() async {
        let rig = await HostedRoutesRig()
        rig.network.reply(Self.main, .fails(.cannotConnectToHost, after: 0.2))
        rig.network.reply(Self.japan, .never)
        let early = rig.chat()
        await rig.clock.advance(to: 60)
        #expect(early.urlError == .cannotConnectToHost && early.endedAt == 15.2)

        let other = await HostedRoutesRig()
        other.network.reply(Self.main, .never)
        other.network.reply(Self.japan, .fails(.cannotFindHost, after: 0.1))
        let late = other.chat()
        await other.clock.advance(to: 60)
        #expect(other.sent.count == 2)
        #expect(late.urlError == .timedOut && late.endedAt == 15)
    }

    @Test(arguments: [false, true])
    func theFirstSendMayStillAnswerAfterTheSecondFailed(withStatus: Bool) async {
        let rig = await HostedRoutesRig()
        rig.network.reply(Self.main, .says("first", after: 8))
        rig.network.reply(Self.japan, withStatus ? .answers(503, Self.page, after: 0.2, type: "text/html") : .fails(.cannotFindHost, after: 0.1))
        let call = rig.chat()
        await rig.clock.advance(to: 60)
        #expect(rig.sent.count == 2)
        #expect(call.texts.map(\.at) == [8] && call.text == "first" && call.error == nil)
    }

    @Test func theFirstSendWinsWhenItAnswersFirst() async {
        let rig = await HostedRoutesRig()
        rig.network.reply(Self.main, .says("first", after: 5.2))
        rig.network.reply(Self.japan, .says("second", after: 0.3))
        let call = rig.chat()
        await rig.clock.advance(to: 60)
        #expect(call.text == "first" && call.error == nil)
        #expect(rig.cancels == [nil, 5.2])
    }

    @Test(arguments: [400, 401, 402, 403, 404, 429, 500, 501, 502, 503, 504, 505, 307])
    func aStatusOfTodaysHostIsAnAnswer(status: Int) async {
        let rig = await HostedRoutesRig()
        rig.network.reply(Self.main, .answers(status, Self.page, after: 0.2, type: "text/html"))
        let call = rig.chat()
        await rig.clock.advance(to: 60)
        #expect(rig.sent.count == 1)
        #expect(call.providerError == HTTPProviders.httpError(provider: .hosted, status: status, body: Array(Self.page.utf8)))
        #expect(call.endedAt == 0.2)
    }

    @Test(arguments: [400, 401, 402, 403, 404, 429, 500, 501, 505, 307])
    func anotherHostsStatusIsAnAnswerToo(status: Int) async {
        let rig = await HostedRoutesRig([Self.japan, Self.main])
        rig.network.reply(Self.japan, .answers(status, Self.page, after: 0.2, type: "text/html"))
        let call = rig.chat()
        await rig.clock.advance(to: 60)
        #expect(rig.hosts == [Self.japan])
        #expect(call.providerError == HTTPProviders.httpError(provider: .hosted, status: status, body: Array(Self.page.utf8)))
    }

    static let gatewayBodies = [
        page, "", "{}", #"{"Message":"Internal Server Error"}"#, #"{"error":"x"}"#, #"{"error":{}}"#, #"{"error":{"type":5}}"#, #"{"type":"x"}"#,
        HostedRoutesReply.serviceError("OpenAIcontent_filter", message: String(repeating: "a", count: 64 * 1024)),
    ]

    @Test(arguments: [502, 503, 504], gatewayBodies)
    func aGatewaysErrorFromAnotherHostIsATransportFailure(status: Int, body: String) async {
        let rig = await HostedRoutesRig([Self.japan, Self.main])
        rig.network.reply(Self.japan, .answers(status, body, after: 0.2))
        rig.network.reply(Self.main, .says("second"))
        let call = rig.chat()
        await rig.clock.advance(to: 60)
        #expect(rig.hosts == [Self.japan, Self.main])
        #expect(rig.times == [0, 0.2])
        #expect(call.text == "second" && call.error == nil)
    }

    @Test(arguments: [502, 503, 504], ["OpenAIcontent_filter", "GeminiBlocked", "ThrottlingException"])
    func theServicesOwnErrorIsAnAnswerFromAnyHost(status: Int, type: String) async {
        let body = HostedRoutesReply.serviceError(type)
        let rig = await HostedRoutesRig([Self.japan, Self.main])
        rig.network.reply(Self.japan, .answers(status, body, after: 0.2))
        let call = rig.chat()
        await rig.clock.advance(to: 60)
        #expect(rig.sent.count == 1)
        #expect(call.providerError == HTTPProviders.httpError(provider: .hosted, status: status, body: Array(body.utf8)))
        if status == 502, type != "ThrottlingException" { #expect(call.providerError == .refused(.hosted)) }
    }

    @Test func theServicesErrorIsReadUpToSixtyFourKiB() async {
        let empty = HostedRoutesReply.serviceError("Overloaded", message: "").utf8.count
        for (size, sends) in [(64 * 1024, 1), (64 * 1024 + 1, 2)] {
            let rig = await HostedRoutesRig([Self.japan, Self.main])
            rig.network.reply(Self.japan, .answers(503, HostedRoutesReply.serviceError("Overloaded", message: String(repeating: "a", count: size - empty))))
            rig.network.reply(Self.main, .says("second"))
            _ = rig.chat()
            await rig.clock.advance(to: 60)
            #expect(rig.sent.count == sends, "\(size) bytes")
        }
    }

    @Test func aGatewaysErrorIsThrownWhenTheOtherRouteFailsToo() async {
        let rig = await HostedRoutesRig([Self.japan, Self.main])
        rig.network.reply(Self.japan, .answers(503, Self.page, after: 0.2, type: "text/html"))
        rig.network.reply(Self.main, .fails(.cannotConnectToHost, after: 0.2))
        let call = rig.chat()
        await rig.clock.advance(to: 60)
        #expect(rig.sent.count == 2)
        #expect(call.providerError == .http(provider: .hosted, status: 503, type: nil, message: Self.page))
        #expect(call.endedAt == 0.4)
    }

    @Test(arguments: [true, false])
    func onceAnAnswerHasBegunNothingIsSentAgain(withText: Bool) async {
        let rig = await HostedRoutesRig()
        let pieces: [(TimeInterval, HostedRoutesReply.Piece)] = withText ? [(2, .text(HostedRoutesReply.line("some")))] : []
        rig.network.reply(Self.main, .streams(headersAfter: 1, pieces + [(3, .fails(.networkConnectionLost))]))
        rig.network.reply(Self.japan, .says("second"))
        let call = rig.chat()
        await rig.clock.advance(to: 60)
        #expect(rig.sent.count == 1)
        #expect(call.text == (withText ? "some" : ""))
        #expect(call.urlError == .networkConnectionLost && call.endedAt == 3)
    }

    @Test func aSecondAnswerThatBreaksIsNotSentAThirdTime() async {
        let rig = await HostedRoutesRig()
        rig.network.reply(Self.main, .says("first", after: 5.5))
        rig.network.reply(Self.japan, .streams(headersAfter: 0.3, [(0.5, .text(HostedRoutesReply.line("some"))), (1, .fails(.networkConnectionLost))]))
        let call = rig.chat()
        await rig.clock.advance(to: 60)
        #expect(rig.sent.count == 2)
        #expect(call.text == "some")
        #expect(call.urlError == .networkConnectionLost && call.endedAt == 6)
    }

    @Test(arguments: [(15.0, 5.0, 20.0), (5, 5, 10), (60, 5, 65), (3, 3, 6)])
    func aSilentCallEndsWithinItsTimeoutAndFiveSeconds(timeout: TimeInterval, second: TimeInterval, end: TimeInterval) async {
        let rig = await HostedRoutesRig()
        rig.network.reply(Self.main, .never)
        rig.network.reply(Self.japan, .never)
        let call = rig.chat(timeout: timeout)
        await rig.clock.advance(to: 200)
        #expect(rig.times == [0, second])
        #expect(call.urlError == .timedOut && call.endedAt == end)
    }

    @Test func aLongAnswerIsNotCut() async {
        let rig = await HostedRoutesRig()
        let chunks = (0...8).map { (TimeInterval(1 + $0 * 5), HostedRoutesReply.Piece.text(HostedRoutesReply.line("\($0) "))) }
        rig.network.reply(Self.main, .streams(headersAfter: 1, chunks + [(41, .text(HostedRoutesReply.stop)), (41, .end)]))
        let call = rig.chat()
        await rig.clock.advance(to: 200)
        #expect(rig.sent.count == 1)
        #expect(call.text == "0 1 2 3 4 5 6 7 8 " && call.error == nil)
    }

    @Test func anAnswerThatFallsSilentTimesOutByItself() async {
        let rig = await HostedRoutesRig()
        rig.network.reply(Self.main, .streams(headersAfter: 1, []))
        let call = rig.chat()
        await rig.clock.advance(to: 200)
        #expect(rig.sent.count == 1)
        #expect(call.urlError == .timedOut && call.endedAt == 16)
    }

    @Test(arguments: [2.0, 5.1])
    func cancellingStopsEverySend(at time: TimeInterval) async {
        let rig = await HostedRoutesRig()
        rig.network.reply(Self.main, .never)
        rig.network.reply(Self.japan, .never)
        let call = rig.chat()
        await rig.clock.advance(to: time)
        call.cancel()
        await rig.clock.advance(to: 60)
        #expect(rig.cancels == Array(repeating: time, count: time < 5 ? 1 : 2))
        #expect(call.endedAt == time && call.texts.isEmpty)
    }

    @Test func cancellingAnAnswerStopsIt() async {
        let rig = await HostedRoutesRig()
        rig.network.reply(Self.main, .never)
        rig.network.reply(Self.japan, .streams(headersAfter: 0.3, [(0.5, .text(HostedRoutesReply.line("some"))), (2, .text(HostedRoutesReply.line("more")))]))
        let call = rig.chat()
        await rig.clock.advance(to: 6)
        call.cancel()
        await rig.clock.advance(to: 60)
        #expect(call.text == "some" && call.endedAt == 6)
        #expect(rig.cancels == [5.3, 6])
    }

    @Test func aStreamNobodyReadsIsCancelled() async {
        let rig = await HostedRoutesRig()
        rig.network.reply(Self.main, .never)
        rig.network.reply(Self.japan, .never)
        var stream: AsyncThrowingStream<BedrockStreamEvent, Error>? = rig.stream()
        await rig.clock.advance(to: 5.1)
        #expect(stream != nil && rig.sent.count == 2)
        stream = nil
        await rig.clock.advance(to: 60)
        #expect(rig.cancels == [5.1, 5.1])
    }

    @Test func aCompletionThatIsEnoughIsStopped() async {
        let rig = await HostedRoutesRig()
        rig.network.reply(Self.main, .fails(.networkConnectionLost, after: 0.2))
        rig.network.reply(Self.japan, .streams(headersAfter: 0.3, [(0.5, .text(HostedRoutesReply.line("enough"))), (2, .text(HostedRoutesReply.line("more")))]))
        let call = HostedRoutesCall<Void>(clock: rig.clock) { [stream = rig.stream(.complete)] call in
            for try await event in stream {
                if case let .textDelta(text) = event { call.heard(text) }
                return
            }
        }
        await rig.clock.advance(to: 60)
        #expect(call.text == "enough" && call.endedAt == 0.7)
        #expect(rig.sent.count == 2 && rig.cancels.last == 0.7)
    }

    @Test func theAnswerDoesNotWaitForTheOtherSendToStop() async {
        let rig = await HostedRoutesRig()
        var stubborn = HostedRoutesReply.never
        stubborn.stopsAfterCancel = 30
        rig.network.reply(Self.main, stubborn)
        rig.network.reply(Self.japan, .says("second"))
        let call = rig.chat()
        await rig.clock.advance(to: 5.3)
        #expect(call.texts.map(\.at) == [5.3] && call.endedAt == 5.3)
        await rig.clock.advance(to: 60)
        #expect(call.text == "second" && rig.sent.count == 2)
    }
}

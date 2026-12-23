#if canImport(Darwin)
import AllInOneIMETestSupport
import Foundation
import Testing
@testable import AllInOneIMECore

struct RenewingSessionSilenceAcceptanceTests {
    typealias Suite = RenewingSessionAcceptanceTests

    static func pause(_ seconds: TimeInterval) async throws { try await Task.sleep(nanoseconds: UInt64(seconds * 1_000_000_000)) }

    static func cancel(_ running: (path: String, task: Task<String, Error>), thenAskOn session: URLSession) async throws {
        running.task.cancel()
        _ = await running.task.result
        #expect(await Suite.until { !ConnectionStub.holds(running.path) }, "the cancelled request still runs")
        #expect(try await Suite.ask(Suite.request("fine.test"), on: session) == ConnectionStub.body)
    }

    static func expectTimeOutAfterItsBody(limit: TimeInterval, on session: URLSession) async throws {
        let path = "/" + UUID().uuidString
        let request = try Suite.request("held.test", path, limit: limit)
        let answer = Task { () -> Int in
            let (bytes, _) = try await HTTPStream.bytes(for: request, session: session)
            var read = 0
            do {
                for try await _ in bytes {
                    read += 1
                    if read == ConnectionStub.body.utf8.count { ConnectionStub.release(path, URLError(.timedOut)) }
                }
            } catch let error as URLError where error.code == .timedOut {
                return read
            }
            return -1
        }
        #expect(await Suite.until { ConnectionStub.holds(path) }, "the request didn't start")
        ConnectionStub.sendBody(path)
        #expect(try await answer.value == ConnectionStub.body.utf8.count, "the time-out came after the whole body")
    }

    @Test(arguments: [(15.0, true), (4.0, false)])
    func oneTimeOutLeavesTheSessionByItsLimit(_ limit: TimeInterval, _ leaves: Bool) async throws {
        let rig = Suite.Rig(), first = rig.client.session
        try await Suite.expectTimeOut(limit: limit, on: first)
        #expect((rig.client.session !== first) == leaves && rig.sessionsMade == (leaves ? 2 : 1))
    }

    @Test func twoShortTimeOutsInARowLeaveTheSession() async throws {
        let rig = Suite.Rig(), first = rig.client.session
        for _ in 0..<2 {
            #expect(rig.client.session === first)
            try await Suite.expectTimeOut(limit: 4, on: first)
        }
        #expect(rig.client.session !== first && rig.sessionsMade == 2)
    }

    @Test(arguments: ["fine.test", "bad.test", "down.test"])
    func anyAnswerBetweenTwoShortTimeOutsStartsTheSumAgain(_ host: String) async throws {
        let rig = Suite.Rig(), first = rig.client.session
        try await Suite.expectTimeOut(limit: 4, on: first)
        #expect(try await Suite.ask(Suite.request(host), on: first) == ConnectionStub.body)
        try await Suite.expectTimeOut(limit: 4, on: first)
        #expect(rig.client.session === first && rig.sessionsMade == 1)
    }

    @Test(.timeLimit(.minutes(1)))
    func aTimeOutAfterAPartOfTheAnswerCountsFromThatPart() async throws {
        let rig = Suite.Rig(), first = rig.client.session
        try await Suite.expectTimeOut(limit: 4, on: first)
        try await Self.expectTimeOutAfterItsBody(limit: 4, on: first)
        #expect(rig.client.session === first, "the part set the sum to zero, then 4 were added")
        try await Suite.expectTimeOut(limit: 4, on: first)
        #expect(rig.client.session !== first && rig.sessionsMade == 2)
    }

    @Test(.timeLimit(.minutes(1)))
    func aLongTimeOutAfterAPartOfTheAnswerLeaves() async throws {
        let rig = Suite.Rig(), first = rig.client.session
        try await Self.expectTimeOutAfterItsBody(limit: 15, on: first)
        #expect(rig.client.session !== first && rig.sessionsMade == 2)
    }

    @Test func aLostConnectionDoesNotCountAsATimeOut() async throws {
        let rig = Suite.Rig(), first = rig.client.session
        try await Suite.expectTimeOut(limit: 4, on: first)
        for _ in 0..<3 { _ = try? await Suite.ask(Suite.request("lost.test"), on: first) }
        #expect(rig.client.session === first && rig.sessionsMade == 1)
    }

    @Test func aRequestCancelledAfterALongSilenceLeavesTheSession() async throws {
        let rig = Suite.Rig(patience: 0.3), first = rig.client.session
        let running = try await Suite.hold(on: first)
        try await Self.pause(0.6)
        running.task.cancel()
        _ = await running.task.result
        #expect(await Suite.until { rig.client.session !== first }, "the cancel kept the session")
        #expect(rig.sessionsMade == 2)
    }

    @Test func manyQuickCancelsInARowKeepTheSession() async throws {
        let rig = Suite.Rig(), first = rig.client.session
        for _ in 0..<20 { try await Self.cancel(Suite.hold(on: first), thenAskOn: first) }
        #expect(rig.client.session === first && rig.sessionsMade == 1)
    }

    @Test func aCancelSoonAfterAByteKeepsTheSession() async throws {
        let rig = Suite.Rig(patience: 1.5), first = rig.client.session
        let running = try await Suite.hold(on: first)
        try await Self.pause(0.9)
        ConnectionStub.sendBody(running.path)
        try await Self.pause(0.9)
        try await Self.cancel(running, thenAskOn: first)
        #expect(rig.client.session === first && rig.sessionsMade == 1)
    }

    @Test func whatFailsOnTheOldSessionAddsNothingToTheNewOne() async throws {
        let rig = Suite.Rig(), first = rig.client.session
        let late = try await Suite.hold(on: first)
        try await Suite.expectTimeOut(limit: 15, on: first)
        let second = rig.client.session
        #expect(second !== first)
        ConnectionStub.release(late.path, URLError(.timedOut))
        _ = await late.task.result
        try await Suite.expectTimeOut(limit: 4, on: second)
        #expect(rig.client.session === second && rig.sessionsMade == 2)
    }
}
#endif

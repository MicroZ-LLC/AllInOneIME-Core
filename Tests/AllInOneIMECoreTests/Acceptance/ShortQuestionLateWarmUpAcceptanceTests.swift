import AllInOneIMETestSupport
import Foundation
import Testing
@testable import AllInOneIMECore

@Suite(.serialized)
struct ShortQuestionLateWarmUpAcceptanceTests {
    typealias Rig = AgentQuestionRig

    final class BusyMac: @unchecked Sendable {
        private let typing = Thread.current
        private let goesOn = DispatchSemaphore(value: 0)
        private let state = Locked<(waits: Bool, goesOn: Bool)>(initialState: (false, false))
        private var isAsking: () -> Bool = { false }
        private var reachedTheAgent: () -> Bool = { true }
        private var checks = 0

        var waits: Bool { state.withLock { $0.waits } }

        func types(in rig: Rig) {
            let (host, fake) = (rig.host, rig.fake)
            isAsking = { if case .translating = host.composer.phase { true } else { false } }
            reachedTheAgent = { fake.last.map { !Rig.sent(to: $0).isEmpty } == true }
        }

        func secureInput() -> Bool {
            if Thread.current === typing {
                if isAsking() { waitForTheAgent() }
            } else if !state.withLock({ $0.goesOn }) {
                state.withLock { $0.waits = true }
                _ = goesOn.wait(timeout: .now() + 60)
            }
            return false
        }

        private func waitForTheAgent() {
            checks += 1
            let end = Date().addingTimeInterval(checks == 1 ? 0.02 : 1)
            while !reachedTheAgent(), Date() < end { Thread.sleep(forTimeInterval: 0.001) }
        }

        func goOn() {
            state.withLock { $0.goesOn = true }
            for _ in 0..<4 { goesOn.signal() }
        }
    }

    struct Round {
        let rig = Rig()
        let mac = BusyMac()

        func ask(_ question: String) throws {
            let mac = mac
            mac.types(in: rig)
            rig.host.session.services.secureInputActive = { mac.secureInput() }
            rig.openList()
            rig.host.type(question)
            try #require(rig.host.composer.oneAtRows.first == .write(.question), "the premise, the row asks AI: \(rig.rows)")
            rig.host.press(FakeHost.enter)
        }

        var conversations: [[Rig.Sent]] { rig.fake.processes.map(Rig.sent) }
    }

    @Test func behindAWarmUpThatRunsLateTheFollowUpOfAShortQuestionStaysInItsConversationTwelveTimesOfTwelve() async throws {
        try await withInterfaceLanguage("en") {
            var conversations: [[[Rig.Sent]]] = []
            for _ in 0..<3 {
                let rounds = (0..<4).map { _ in Round() }
                defer {
                    rounds.forEach { $0.mac.goOn() }
                    rounds.forEach { $0.rig.end() }
                }
                for round in rounds { try round.ask("john") }
                for round in rounds { try round.rig.answer("A name.") }
                let host = rounds[0].rig.host
                host.settle(timeout: 1) { rounds.allSatisfy(\.mac.waits) }
                let late = rounds.filter(\.mac.waits)
                rounds.forEach { $0.mac.goOn() }
                if !late.isEmpty { host.settle(timeout: 2) { late.allSatisfy { $0.rig.fake.processes.count > 1 } } }
                for round in rounds {
                    round.rig.followUp("tell me more about it")
                    round.rig.host.settle(timeout: Rig.patience) { round.conversations.flatMap { $0 }.count > 1 }
                }
                conversations += rounds.map(\.conversations)
            }
            let expected = [[Rig.Sent(text: "john"), Rig.Sent(text: "tell me more about it")]]
            let other = conversations.filter { $0 != expected }
            #expect(conversations.count == 12 && other.isEmpty, "\(other.count) of \(conversations.count) began again: \(other.first ?? [])")
        }
    }
}

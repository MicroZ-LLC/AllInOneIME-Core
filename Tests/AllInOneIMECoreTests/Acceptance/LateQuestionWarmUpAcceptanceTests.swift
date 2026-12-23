import AllInOneIMETestSupport
import Foundation
import Testing
@testable import AllInOneIMECore

@Suite(.serialized)
struct LateQuestionWarmUpAcceptanceTests {
    typealias Review = Quality079EgressReview3AcceptanceTests

    final class SlowMac: @unchecked Sendable {
        private let typing = Thread.current
        private let answered = DispatchSemaphore(value: 0)
        private let state = Locked<(waits: Bool, ends: Bool)>(initialState: (false, false))

        var waits: Bool { state.withLock { $0.waits } }

        func secureInput() -> Bool {
            guard Thread.current !== typing, !state.withLock({ $0.ends }) else { return false }
            state.withLock { $0.waits = true }
            _ = answered.wait(timeout: .now() + 60)
            return false
        }

        func goOn() {
            state.withLock { $0.ends = true }
            answered.signal()
        }
    }

    @Test func aWarmUpThatRunsAfterTheAnswerKeepsTheConversation() async throws {
        try await withInterfaceLanguage("en") {
            let session = Review.SessionRig(words: ["Phoenix", "Orion", "Zephyr"]), rig = session.rig, mac = SlowMac()
            rig.host.session.services.secureInputActive = { mac.secureInput() }
            rig.pick("question")
            try #require(rig.host.settle(timeout: 10) { mac.waits }, "the premise: the warm-up began and waits")
            rig.host.type("tell me about Phoenix and Orion")
            rig.host.press(FakeHost.enter)
            try #require(rig.host.settle(timeout: 10) { session.fake.last?.messages.isEmpty == false }, "the premise: the question was asked")
            let process = try #require(session.fake.last)
            process.started()
            process.text("Fine.")
            process.done("Fine.")
            try #require(rig.host.settle(timeout: 10) { rig.composer.phase == .choosing && rig.host.session.lastAnswer?.by == .claudeSession })
            let asked = process.messages.first ?? ""
            try #require(asked.contains("[ITEM_1] and [ITEM_2]"), "the premise: \(asked)")
            mac.goOn()
            rig.wait(0.5)
            let mark = rig.mark()
            rig.host.press(Review.commandReturn)
            rig.host.type("and Orion and Zephyr?")
            rig.host.press(AskRowsRig.optionDigit(1))
            rig.host.settle(timeout: 10) { rig.sinks(after: mark).entries.contains { $0.sink == "claude session" } }
            let sent = rig.sinks(after: mark).entries.filter { $0.sink == "claude session" }.map(\.text)
            #expect(sent == ["and [ITEM_2] and [ITEM_3]?"], "the conversation began again behind the answer: \(sent)")
        }
    }
}

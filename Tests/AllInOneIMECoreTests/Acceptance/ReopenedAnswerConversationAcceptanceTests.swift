import AllInOneIMETestSupport
import Foundation
import Testing
@testable import AllInOneIMECore

@Suite(.serialized)
struct ReopenedAnswerConversationAcceptanceTests {
    typealias Rig = AgentQuestionRig

    static let longerThanAWarmUpWaits: TimeInterval = 1.5

    static func reads(_ rig: Rig, for seconds: TimeInterval = longerThanAWarmUpWaits) {
        rig.host.settle(timeout: seconds) { rig.fake.processes.count > 1 }
    }

    @Test func aFollowUpSentASecondAfterTheLastAnswerWasOpenedAgainStaysInItsConversation() async throws {
        try await withInterfaceLanguage("en") {
            let rig = Rig()
            defer { rig.end() }
            rig.ask("which rivers flow north")
            let process = try rig.answer("The Nile does.")
            rig.leaveAndComeBack()
            try rig.openTheLastAnswer()
            Self.reads(rig)
            rig.followUp("name another one")
            rig.expectOneConversation(process, holding: [.init(text: "which rivers flow north"), .init(text: "name another one")])
        }
    }

    @Test func eachFollowUpOfALastAnswerThatIsOpenedAgainAndAgainStaysInItsConversation() async throws {
        try await withInterfaceLanguage("en") {
            let rig = Rig(), questions = ["which rivers flow north", "name another one", "and one in Asia"]
            defer { rig.end() }
            rig.ask(questions[0])
            let process = try rig.answer("The Nile does.")
            for round in 2...questions.count {
                rig.leaveAndComeBack()
                try rig.openTheLastAnswer()
                Self.reads(rig)
                rig.followUp(questions[round - 1])
                rig.expectOneConversation(process, holding: questions.prefix(round).map { .init(text: $0) }, "round \(round)")
                guard rig.fake.processes.count == 1 else { return }
                try rig.answer("Answer \(round).", round: round)
            }
        }
    }

    @Test func thePictureOfTheFirstQuestionStaysKnownWhenItsAnswerIsOpenedAgain() async throws {
        try await withInterfaceLanguage("en") {
            let rig = Rig()
            defer { rig.end() }
            rig.openQuestion()
            try rig.pasteThePicture()
            rig.host.type("what is in the picture")
            rig.host.press(FakeHost.enter)
            let process = try rig.answer("A red bicycle.")
            let first = try #require(Rig.sent(to: process).first)
            try #require(first.pictures == [Rig.Reader.picture.base64] && first.text.contains("what is in the picture"),
                         "the premise: the agent got the picture: \(first)")
            rig.leaveAndComeBack()
            try rig.openTheLastAnswer()
            Self.reads(rig)
            rig.followUp("which colour is it")
            rig.expectOneConversation(process, holding: [first, .init(text: "which colour is it")])
        }
    }

    @Test func aFollowUpSentAtOnceStaysInItsConversation() async throws {
        try await withInterfaceLanguage("en") {
            let rig = Rig()
            defer { rig.end() }
            rig.ask("which rivers flow north")
            let process = try rig.answer("The Nile does.")
            rig.leaveAndComeBack()
            try rig.openTheLastAnswer()
            rig.followUp("name another one")
            rig.expectOneConversation(process, holding: [.init(text: "which rivers flow north"), .init(text: "name another one")])
        }
    }

    @Test func aFollowUpInAnAnswerThatWasNotLeftStaysInItsConversation() async throws {
        try await withInterfaceLanguage("en") {
            let rig = Rig()
            defer { rig.end() }
            rig.ask("which rivers flow north")
            let process = try rig.answer("The Nile does.")
            Self.reads(rig)
            rig.followUp("name another one")
            rig.expectOneConversation(process, holding: [.init(text: "which rivers flow north"), .init(text: "name another one")])
        }
    }

    @Test func aNewQuestionBesideTheLastAnswerIsANewConversation() async throws {
        try await withInterfaceLanguage("en") {
            let rig = Rig()
            defer { rig.end() }
            rig.ask("which rivers flow north")
            let process = try rig.answer("The Nile does.")
            rig.leaveAndComeBack()
            rig.ask("how old is the moon")
            let asked = rig.host.settle(timeout: Rig.patience) { rig.fake.processes.count == 2 && rig.fake.last.map { !Rig.sent(to: $0).isEmpty } == true }
            try #require(asked, "\(rig.fake.processes.count) agents")
            #expect(Rig.sent(to: process) == [.init(text: "which rivers flow north")])
            #expect(rig.fake.last.map(Rig.sent) == [.init(text: "how old is the moon")])
        }
    }
}

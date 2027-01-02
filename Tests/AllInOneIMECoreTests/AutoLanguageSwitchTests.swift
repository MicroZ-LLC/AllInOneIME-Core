import Foundation
import Testing
@testable import AllInOneIMECore
import AllInOneIMETestSupport

@Suite(.serialized)
struct AutoLanguageSwitchTests {
    let rig = AutoLanguageSessionTests()

    @Test(arguments: [false, true]) func aSwitchWhileTheConversationIsReadAgainIsTheNewOnes(_ beforeTheRead: Bool) async throws {
        try await withInterfaceLanguage("en") {
            let learned = rig.newLearned()
            learned.conversationTyped(try #require(rig.key("english-team - Acme")), in: .english)
            let host = rig.host(learned: learned)
            rig.answer(host, before: "Thanks, see you at the standup tomorrow")
            #expect(host.composer.inputLanguage == .english, "chosen automatically")
            host.send(.pointerDown)
            if beforeTheRead { rig.tapShift(host) }
            host.fireTimers { if case .autoLanguage = $0 { true } else { false } }
            #expect(host.conversationReads.count == 2, "read again after the click")
            if !beforeTheRead { rig.tapShift(host) }
            #expect(host.composer.inputLanguage == .chinese, "the user's switch")
            rig.answer(host, title: "english-team - Acme", before: "")
            #expect(host.composer.inputLanguage == .chinese)
            #expect(host.session.autoLanguage.userSwitched)
            #expect(learned.conversationLanguage(rig.key("english-team - Acme")) == .chinese)
            #expect(learned.conversationLanguage(rig.key("general - Acme")) == nil, "not the conversation left")
        }
    }

    @Test(arguments: [false, true]) func textPutInWhileTheConversationIsReadAgainIsTheNewOnes(_ typedFirst: Bool) async throws {
        try await withInterfaceLanguage("en") {
            let learned = rig.newLearned()
            let old = try #require(rig.key("general - Acme")), new = try #require(rig.key("random - Acme"))
            learned.conversationTyped(old, in: .chinese)
            let host = rig.host(learned: learned)
            rig.answer(host)
            #expect(host.composer.inputLanguage == .chinese, "the old conversation's")
            host.send(.pointerDown)
            rig.tapShift(host)
            if typedFirst { host.type("ok ") }
            host.fireTimers { if case .autoLanguage = $0 { true } else { false } }
            if !typedFirst { host.type("ok ") }
            #expect(learned.conversationLanguage(old) == .chinese, "held while the read is on its way")
            rig.answer(host, title: "random - Acme", before: "ok ")
            #expect(host.composer.inputLanguage == .english)
            #expect(learned.conversationLanguage(new) == .english)
            #expect(learned.conversationLanguage(old) == .chinese, "not the conversation left")
            host.type("thanks ")
            #expect(!host.session.autoLanguage.held)
        }
    }

    @Test func aSwitchWhileTheSameConversationIsReadAgainIsItsOwn() async throws {
        await withInterfaceLanguage("en") {
            let learned = rig.newLearned()
            let host = rig.host(learned: learned)
            rig.answer(host)
            host.send(.pointerDown)
            host.fireTimers { if case .autoLanguage = $0 { true } else { false } }
            rig.tapShift(host)
            #expect(learned.conversationLanguage(rig.key("general - Acme")) == nil, "not yet: the answer tells which")
            rig.answer(host)
            #expect(host.composer.inputLanguage == .english)
            #expect(learned.conversationLanguage(rig.key("general - Acme")) == .english)
        }
    }

    @Test(arguments: [false, true]) func aSwitchBeforeTheFirstReadIsItsConversationsToo(_ typesToo: Bool) async {
        await withInterfaceLanguage("en") {
            let learned = rig.newLearned()
            let host = rig.host(learned: learned)
            rig.tapShift(host)
            if typesToo { host.type("ok ") }
            #expect(learned.conversationLanguage(rig.key("general - Acme")) == nil, "the title isn't read yet")
            rig.answer(host)
            #expect(host.composer.inputLanguage == .english)
            #expect(learned.conversationLanguage(rig.key("general - Acme")) == .english)
        }
    }

    @Test func aSwitchWithNoReadOnItsWayIsKeptAtOnce() async {
        await withInterfaceLanguage("en") {
            let learned = rig.newLearned()
            let host = rig.host(learned: learned)
            rig.answer(host)
            rig.tapShift(host)
            #expect(learned.conversationLanguage(rig.key("general - Acme")) == .english)
        }
    }
}

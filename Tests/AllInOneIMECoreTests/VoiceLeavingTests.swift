import Foundation
import Testing
@testable import AllInOneIMECore
import AllInOneIMETestSupport

@Suite(.serialized)
struct VoiceLeavingTests {
    func host() -> FakeHost {
        var services = SessionServices(loadSettings: {
            var config = Config.default
            config.uiLanguage = "en"
            config.voiceInput = true
            return config
        })
        services.levelOne = { .engine(FakeEngine()) }
        services.voiceSupported = { true }
        services.isVoiceKeyHeld = { true }
        let host = FakeHost(services: services)
        host.focus()
        return host
    }

    func listening(_ host: FakeHost) -> Int? {
        host.modifiers(ModifierChange(key: .function, modifiers: .function, timestamp: 100))
        host.fireTimers()
        guard case let .startVoice(id, _)? = host.platformActions.last else { return nil }
        host.send(.voice(.text("你好", id: id)))
        return id
    }

    @Test(arguments: [SessionEvent.pointerDown, .blur]) func leavingWhileTheKeyIsHeldPutsNothingIn(_ event: SessionEvent) async throws {
        try await Features.$voiceInputInTests.withValue(true) {
            try await withInterfaceLanguage("en") {
                let host = host()
                let id = try #require(listening(host), "no dictation: \(host.platformActions)")
                #expect(host.composer.voice == .listening(id: id, text: "你好"))
                host.send(event)
                #expect(host.composer.voice == .off)
                #expect(host.platformActions.contains(.cancelVoice(id: id)), "\(host.platformActions)")
                #expect(host.document.isEmpty, "nothing heard goes in (\(host.document))")
                host.modifiers(ModifierChange(key: .function, modifiers: [], timestamp: 101))
                host.send(.voice(.finished("你好。", id: id)))
                #expect(host.document.isEmpty && host.composer.voice == .off, "\(host.document)")
                #expect(!host.platformActions.contains(.stopVoice(id: id)), "\(host.platformActions)")
            }
        }
    }

    @Test func aClickAfterTheReleaseKeepsWhatWasHeard() async throws {
        try await Features.$voiceInputInTests.withValue(true) {
            try await withInterfaceLanguage("en") {
                let host = host()
                let id = try #require(listening(host), "no dictation: \(host.platformActions)")
                host.modifiers(ModifierChange(key: .function, modifiers: [], timestamp: 101))
                #expect(host.composer.voice == .finishing(id: id, text: "你好"))
                host.send(.pointerDown)
                #expect(host.document == "你好", "\(host.document)")
            }
        }
    }
}

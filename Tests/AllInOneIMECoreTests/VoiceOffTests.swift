import AllInOneIMETestSupport
import Foundation
import Testing
@testable import AllInOneIMECore

@Suite(.serialized, MemorySecrets(), VoiceSwitchedOff())
struct VoiceOffTests {
    static let voiceWords = ["voiceInput", "dictat", "Hold right", "speech", "microphone", "说话", "语音", "麦克风"]

    @Test func theSwitchIsOnAndATaskCanTurnItOff() {
        #expect(Features.voiceInputShipped && !Features.voiceInput)
        #expect(Features.$voiceInputInTests.withValue(nil) { Features.voiceInput })
        #expect(!Features.voiceInput)
    }

    @Test func theSettingsDocumentsHaveNoVoiceFields() throws {
        for language in ["en", "zh"] {
            for platform in [SettingsPlatform.mac, .windows] {
                let (service, url) = try service(#"{"uiLanguage": "\#(language)", "voiceInputOn": true, "actionKey": "optionTap"}"#,
                                                 platform: platform)
                let document = service.document()
                #expect(document.field("voiceInput") == nil, "\(platform) \(language)")
                let text = String(decoding: try JSONEncoder().encode(document), as: UTF8.self)
                for word in Self.voiceWords { #expect(!text.contains(word), "\(platform) \(language): \(word)") }
                if case let .failure(problem) = service.set("voiceInput", to: .bool(false)) {
                    #expect(problem.code == .unknownField)
                } else {
                    Issue.record("voiceInput was set (\(platform))")
                }
                #expect((try? service.set("typeOut", to: .bool(true)).get()) != nil)
                #expect(try Config.load(from: url).voiceInput)
            }
        }
    }

    @Test func theActionKeysNoteDoesNotTellOfDictation() {
        for terms in [PlatformTerms.mac, .windows] {
            for key in [ActionKey.enter, .optionTap, .optionSpace, .space] {
                #expect(!UIText.actionKeyNote(key, terms: terms).contains("dictat"), "\(key)")
            }
        }
    }

    @Test func theComposerHasVoiceDisabled() async {
        #expect(!Composer().voiceEnabled)
        await withInterfaceLanguage("en") {
            let host = host()
            #expect(!host.composer.voiceEnabled)
            #expect(!host.composer.messages.codeNotRun.contains("dictated"))
        }
    }

    @Test func holdingTheVoiceKeyDoesNothing() async {
        await withInterfaceLanguage("en") {
            let host = host()
            let before = host.outputs.count
            host.modifiers(ModifierChange(key: .function, modifiers: .function, timestamp: 100))
            #expect(!host.timers.contains { if case .voiceHold = $0 { true } else { false } }, "\(host.timers)")
            host.fireTimers()
            host.modifiers(ModifierChange(key: .function, modifiers: [], timestamp: 103))
            #expect(host.composer.voice == .off && !host.composer.isComposing)
            #expect(!host.platformActions.contains { if case .startVoice = $0 { true } else { false } }, "\(host.platformActions)")
            let notices = host.outputs.dropFirst(before).filter { if case .notice = $0 { true } else { false } }
            #expect(notices.isEmpty && host.noticeAlone == nil, "\(notices)")
        }
    }

    @Test func theAssistantIsNotToldOfVoice() {
        var config = Config.default
        config.voiceInput = false
        for compact in [false, true] {
            let request = AIConfigPrompt.request("turn on voice input", context: .init(config: config), compact: compact)
            let system = request.system.map(\.text).joined()
            for word in Self.voiceWords + ["voice"] { #expect(!system.contains(word), "compact \(compact): \(word)") }
        }
    }

    @Test func theDoctorHasNoMicrophoneCheck() {
        var facts = Doctor.Facts()
        facts.config = .default
        #expect(!Doctor.findings(facts, chinese: false).contains { $0.fix == .openPrivacy(.microphone) || $0.title.contains("microphone") })
    }

    func service(_ text: String, platform: SettingsPlatform) throws -> (SettingsService, URL) {
        let folder = TestScratch.temporary("voice-off-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        let url = folder.appendingPathComponent("config.json")
        try Data(text.utf8).write(to: url)
        let library = PluginLibrary(directory: folder.appendingPathComponent("plugins", isDirectory: true))
        return (SettingsService(store: SettingsStore(configURL: url), platform: platform, library: library), url)
    }

    func host() -> FakeHost {
        var config = Config.default
        config.uiLanguage = "en"
        config.voiceInput = true
        let engine = FakeEngine()
        var services = SessionServices(loadSettings: { config })
        services.levelOne = { .engine(engine) }
        services.voiceSupported = { true }
        services.isVoiceKeyHeld = { true }
        let host = FakeHost(services: services)
        host.focus()
        return host
    }
}

struct VoiceSwitchedOff: SuiteTrait, TestTrait, TestScoping {
    var isRecursive: Bool { true }

    func scopeProvider(for test: Test, testCase: Test.Case?) -> VoiceSwitchedOff? {
        testCase == nil ? nil : self
    }

    func provideScope(for test: Test, testCase: Test.Case?, performing function: @Sendable () async throws -> Void) async throws {
        try await Features.$voiceInputInTests.withValue(false) { try await function() }
    }
}

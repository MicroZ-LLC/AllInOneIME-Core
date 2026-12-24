import AllInOneIMETestSupport
import Foundation
import Testing
@testable import AllInOneIMECore

@Suite(.serialized)
struct VoiceLimitTests {
    typealias Rig = VoicePairTests.Rig

    func voiceOn<T>(_ body: () throws -> T) async rethrows -> T {
        try await Features.$voiceInputInTests.withValue(true) { try await withInterfaceLanguage("en") { try body() } }
    }

    func rig(limit: String? = nil) -> Rig {
        Rig(file: limit.map { #"{"voiceLimitMinutes": \#($0)}"# })
    }

    func stopsAfter(_ seconds: TimeInterval, _ rig: Rig, _ context: String) throws {
        let clock = SessionClock(rig)
        let id = try rig.handsFree()
        var said = 0, elapsed: TimeInterval = 0
        while elapsed + 20 < seconds {
            clock.advance(20)
            elapsed += 20
            said += 1
            rig.host.send(.voice(.text("hello world \(said)", id: id)))
        }
        clock.advance(seconds - elapsed - 0.5)
        #expect(rig.host.composer.listensHandsFree && rig.stops.isEmpty && rig.cancels.isEmpty,
                "\(context): stopped before \(seconds) s: \(rig.host.platformActions)")
        clock.advance(0.5)
        #expect(rig.stops == [id] && rig.cancels.isEmpty, "\(context): not stopped at \(seconds) s: \(rig.host.platformActions)")
        #expect(rig.host.composer.voice == .finishing(id: id, text: "hello world \(said)"), "\(context): \(rig.host.composer.voice)")
    }

    @Test func handsFreeStopsAfterTenMinutesThoughNewWordsKeepComingNotBefore() async throws {
        try await voiceOn {
            let rig = rig(), clock = SessionClock(rig)
            let id = try rig.handsFree()
            for said in 1...29 {
                clock.advance(20)
                rig.host.send(.voice(.text("hello world \(said)", id: id)))
            }
            clock.advance(19.5)
            #expect(rig.host.composer.voice == .listening(id: id, text: "hello world 29"), "\(rig.host.composer.voice)")
            #expect(rig.stops.isEmpty && rig.cancels.isEmpty, "stopped before 10 minutes: \(rig.host.platformActions)")
            clock.advance(0.5)
            #expect(rig.stops == [id] && rig.cancels.isEmpty, "not stopped at 10 minutes: \(rig.host.platformActions)")
            #expect(rig.host.composer.voice == .finishing(id: id, text: "hello world 29"), "\(rig.host.composer.voice)")
            #expect(!rig.host.composer.actsAfterVoice)
            rig.host.send(.voice(.finished("hello world 29 and more", id: id)))
            #expect(rig.host.document == "hello world 29 and more" && rig.host.composer.voice == .off, "\(rig.host.document)")
            #expect(rig.notices.isEmpty, "\(rig.notices)")
            clock.advance(3600)
            #expect(rig.starts == [id] && rig.stops == [id] && rig.cancels.isEmpty, "\(rig.host.platformActions)")
        }
    }

    @Test(arguments: [("1", 60.0), ("5", 300), ("30", 1800), ("60", 3600), (nil, 600), ("0", 60), ("-3", 60), ("61", 3600),
                      ("1000", 3600), (#""ten""#, 600), ("null", 600)])
    func theConfiguredLimitIsUsed(_ limit: String?, _ seconds: TimeInterval) async throws {
        try await voiceOn { try stopsAfter(seconds, rig(limit: limit), "voiceLimitMinutes \(limit ?? "absent")") }
    }

    @Test func nothingHeardAtTheLimitEndsLikeACancel() async throws {
        try await voiceOn {
            let rig = rig(limit: "1"), clock = SessionClock(rig)
            rig.tapPair()
            let id = try #require(rig.starts.last, "no dictation: \(rig.host.platformActions)")
            for text in ["uh", "", " ", ""] {
                clock.advance(14)
                rig.host.send(.voice(.text(text, id: id)))
            }
            clock.advance(3.5)
            #expect(rig.host.composer.listensHandsFree && rig.cancels.isEmpty && rig.stops.isEmpty, "\(rig.host.platformActions)")
            clock.advance(0.5)
            #expect(rig.cancels == [id] && rig.stops.isEmpty, "\(rig.host.platformActions)")
            #expect(rig.host.composer.voice == .off && !rig.host.composer.listensHandsFree, "\(rig.host.composer.voice)")
            rig.host.send(.voice(.finished("", id: id)))
            #expect(rig.host.document.isEmpty && rig.notices.isEmpty, "\(rig.host.document) \(rig.notices)")
        }
    }

    @Test func holdingFnHasNoLimit() async throws {
        try await voiceOn {
            let rig = rig(limit: "1"), clock = SessionClock(rig)
            rig.fn(true)
            rig.wait(1)
            let id = try #require(rig.starts.last, "no hold: \(rig.host.platformActions)")
            for said in 1...180 {
                rig.host.send(.voice(.text("hello world \(said)", id: id)))
                clock.advance(20)
            }
            #expect(rig.host.composer.voice == .listening(id: id, text: "hello world 180"), "\(rig.host.composer.voice)")
            #expect(rig.stops.isEmpty && rig.cancels.isEmpty, "\(rig.host.platformActions)")
            rig.fn(false)
            #expect(rig.stops == [id])
        }
    }

    @Test func theWordsGoIntoACommandsDraftAndNothingRuns() async throws {
        try await voiceOn {
            let rig = rig(limit: "1")
            rig.host.type("@i")
            rig.host.press(FakeHost.tab)
            #expect(rig.host.composer.draftCommand != nil, "no command draft: \(rig.host.composer.draft)")
            try stopsAfter(60, rig, "a command's draft")
            #expect(!rig.host.composer.actsAfterVoice)
            let id = try #require(rig.stops.last)
            rig.host.send(.voice(.finished("hello world", id: id)))
            #expect(rig.host.composer.draft.hasSuffix("hello world") && !rig.host.composer.isLevelTwo,
                    "\(rig.host.composer.draft) \(rig.host.composer.phase)")
            #expect(rig.host.document.isEmpty, "\(rig.host.document)")
        }
    }

    @Test func anEarlierRecordingsLimitEndsNothing() async throws {
        try await voiceOn {
            let rig = rig(limit: "1"), clock = SessionClock(rig)
            let first = try rig.handsFree()
            clock.advance(20)
            rig.tapPair()
            rig.host.send(.voice(.finished("hello world", id: first)))
            clock.advance(20)
            let second = try rig.handsFree()
            #expect(second != first)
            for said in 1...3 {
                clock.advance(15)
                rig.host.send(.voice(.text("hello again \(said)", id: second)))
            }
            #expect(rig.host.composer.voice == .listening(id: second, text: "hello again 3"), "\(rig.host.composer.voice)")
            #expect(rig.stops == [first] && rig.cancels.isEmpty, "\(rig.host.platformActions)")
            clock.advance(15)
            #expect(rig.stops == [first, second] && rig.cancels.isEmpty, "\(rig.host.platformActions)")
        }
    }

    @Test func aRecordingEndedOtherwiseLeavesALimitThatDoesNothing() async throws {
        try await voiceOn {
            let rig = rig(limit: "1"), clock = SessionClock(rig)
            let id = try rig.handsFree()
            clock.advance(20)
            rig.host.press(FakeHost.escape)
            #expect(rig.cancels == [id])
            clock.advance(3600)
            #expect(rig.starts == [id] && rig.cancels == [id] && rig.stops.isEmpty, "\(rig.host.platformActions)")
            #expect(rig.host.document.isEmpty && rig.host.composer.voice == .off)
        }
    }

    static let heard = ["words the limit stopped, the first", "words the limit stopped, the other"]

    @Test func theLogSaysLimitNeverTheWords() async throws {
        try await voiceOn {
            let rig = rig(limit: "1"), clock = SessionClock(rig)
            let lines = Locked<[String]>(initialState: [])
            let stop = CoreLog.listen { message in lines.withLock { $0.append(message) } }
            defer { stop() }
            rig.tapPair()
            let id = try #require(rig.starts.last, "no dictation: \(rig.host.platformActions)")
            for index in 0..<5 {
                clock.advance(10)
                rig.host.send(.voice(.text(Self.heard[index % 2], id: id)))
            }
            clock.advance(10)
            let all = lines.withLock { $0 }
            let count = Self.heard[0].count
            #expect(all.filter { $0.hasSuffix(", \(count) chars)") } == ["voice \(id) stopped (limit, \(count) chars)"], "\(all)")
            #expect(!all.contains { $0.contains("words the limit") }, "\(all)")
        }
    }

    @Test func theLogSaysLimitWithNothingHeard() async throws {
        try await voiceOn {
            let rig = rig(limit: "1"), clock = SessionClock(rig)
            let lines = Locked<[String]>(initialState: [])
            let stop = CoreLog.listen { message in lines.withLock { $0.append(message) } }
            defer { stop() }
            rig.tapPair()
            let id = try #require(rig.starts.last, "no dictation: \(rig.host.platformActions)")
            for text in ["uh", "", "uh", ""] {
                clock.advance(14)
                rig.host.send(.voice(.text(text, id: id)))
            }
            clock.advance(4)
            #expect(lines.withLock { $0 }.contains("voice \(id) cancelled (limit, 0 chars)"), "\(lines.withLock { $0 })")
        }
    }

    @Test(arguments: [("1", 1), ("5", 5), ("60", 60), ("0", 1), ("-3", 1), ("61", 60), ("1000", 60), ("10", nil), (nil, nil),
                      (#""ten""#, nil), ("2.5", nil), ("null", nil)])
    func theFileIsReadClampedAndWrittenBack(_ limit: String?, _ minutes: Int?) throws {
        let text = limit.map { #"{"voiceInputOn": true, "voiceLimitMinutes": \#($0)}"# } ?? #"{"voiceInputOn": true}"#
        let config = try JSONDecoder().decode(Config.self, from: Data(text.utf8))
        let written = try #require(try JSONSerialization.jsonObject(with: JSONEncoder().encode(config)) as? [String: Any])
        #expect(written["voiceLimitMinutes"] as? Int == minutes, "\(limit ?? "absent"): \(written["voiceLimitMinutes"] ?? "none")")
        #expect(written["voiceInputOn"] as? Bool == true)
        let defaults = try #require(try JSONSerialization.jsonObject(with: JSONEncoder().encode(Config.default)) as? [String: Any])
        #expect(defaults["voiceLimitMinutes"] == nil && defaults["voiceInputOn"] as? Bool == false)
    }

    @Test func itSyncsAsTheVoiceSwitchDoes() throws {
        #expect(ICloudSync.category(of: "voiceLimitMinutes") == .settings)
        #expect(ICloudSync.category(of: "voiceInputOn") == .settings)
        let env = ICloudSync.Environment()
        for minutes in [1.0, 5, 10, 60] { #expect(ICloudSync.problem("voiceLimitMinutes", .number(minutes), environment: env) == nil) }
        for minutes in [0.0, -1, 61, 1e300] {
            #expect(ICloudSync.problem("voiceLimitMinutes", .number(minutes), environment: env) == .outOfRange, "\(minutes)")
        }
        #expect(ICloudSync.problem("voiceLimitMinutes", .number(2.5), environment: env) == .wrongType)
        #expect(ICloudSync.problem("voiceLimitMinutes", .string("10"), environment: env) == .wrongType)
        #expect(ICloudSync.problem("voiceLimitMinutes", nil, environment: env) == nil)
        let applied = ICloudSync.applying(["voiceLimitMinutes": .number(30)], to: .default, environment: env)
        #expect(applied.applied == ["voiceLimitMinutes"] && applied.rejected.isEmpty)
        #expect(AIConfig.encoded(applied.config)["voiceLimitMinutes"] == .number(30))
        let deletion: [String: AIConfig.JSONValue?] = ["voiceLimitMinutes": nil]
        let deleted = ICloudSync.applying(deletion, to: applied.config, environment: env)
        #expect(deleted.applied == ["voiceLimitMinutes"] && AIConfig.encoded(deleted.config)["voiceLimitMinutes"] == nil)
        #expect(deleted.config.voiceLimit == 600)
    }

    @Test func theAssistantCantChangeItAsItCantTheVoiceSwitch() {
        #expect(AIConfig.Key.parse("voiceInputOn") == .forbidden("voiceInputOn", secret: false))
        #expect(AIConfig.Key.parse("voiceLimitMinutes") == .forbidden("voiceLimitMinutes", secret: false))
        #expect(Doctor.knownConfigKeys.contains("voiceLimitMinutes"))
    }
}

extension SettingsServiceTests {
    @Test func theVoiceLimitIsAChoiceUnderTheVoiceSwitchWhileItIsOn() async throws {
        try await Features.$voiceInputInTests.withValue(true) {
            try await withInterfaceLanguage("en") {
                let (mac, url) = try service(#"{"uiLanguage": "en", "voiceInputOn": true}"#, platform: .mac)
                defer { try? FileManager.default.removeItem(at: url.deletingLastPathComponent()) }
                let input = try #require(mac.document().sections.first { $0.id == "input" }).fields.map(\.id)
                let voice = try #require(input.firstIndex(of: "voiceInput"))
                #expect(input.firstIndex(of: "voiceLimitMinutes") == voice + 1, "\(input)")
                let field = try #require(mac.document().field("voiceLimitMinutes"))
                #expect(field.kind == .choice && field.value == .number(10) && field.platforms == [.mac], "\(field)")
                #expect(field.choices?.map(\.value) == [1.0, 5, 10, 30, 60].map(AIConfig.JSONValue.number), "\(field)")
                #expect(field.choices?.map(\.label) == ["1 minute", "5 minutes", "10 minutes", "30 minutes", "60 minutes"], "\(field)")
                #expect(field.label == "Hands-free talking stops after", "\(field.label)")
                #expect((try? mac.set("voiceLimitMinutes", to: .number(30)).get()) != nil)
                func written() throws -> Any? {
                    try (JSONSerialization.jsonObject(with: Data(contentsOf: url)) as? [String: Any])?["voiceLimitMinutes"]
                }
                #expect(try written() as? Int == 30 && mac.document().field("voiceLimitMinutes")?.value == .number(30))
                #expect((try? mac.set("voiceLimitMinutes", to: .number(7)).get()) == nil)
                #expect(try written() as? Int == 30)
                #expect((try? mac.set("voiceInput", to: .bool(false)).get()) != nil)
                #expect(mac.document().field("voiceLimitMinutes") == nil)
                let (windows, folder) = try service(#"{"uiLanguage": "en", "voiceInputOn": true}"#)
                defer { try? FileManager.default.removeItem(at: folder.deletingLastPathComponent()) }
                #expect(windows.document().field("voiceLimitMinutes") == nil)
            }
        }
    }

    @Test(arguments: [(15, 15.0), (90, 60)])
    func aVoiceLimitOnlyTheFileNamesIsAmongTheChoices(_ limit: Int, _ shown: Double) async throws {
        try await Features.$voiceInputInTests.withValue(true) {
            try await withInterfaceLanguage("en") {
                let file = #"{"uiLanguage": "en", "voiceInputOn": true, "voiceLimitMinutes": \#(limit)}"#
                let (mac, url) = try service(file, platform: .mac)
                defer { try? FileManager.default.removeItem(at: url.deletingLastPathComponent()) }
                let field = try #require(mac.document().field("voiceLimitMinutes"))
                let offered: [Double] = shown == 15 ? [1, 5, 10, 15, 30, 60] : [1, 5, 10, 30, 60]
                #expect(field.value == .number(shown) && field.choices?.map(\.value) == offered.map(AIConfig.JSONValue.number), "\(field)")
                #expect(field.choices?.allSatisfy { $0.disabled == nil } == true, "\(field)")
                #expect(shown != 15 || field.choices?.first { $0.value == .number(15) }?.label == "15 minutes", "\(field)")
            }
        }
    }
}

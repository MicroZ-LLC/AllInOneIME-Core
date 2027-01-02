import Foundation
import Testing
@testable import AllInOneIMECore
import AllInOneIMETestSupport

private let switchKeyName = "translateAsYouType"

private func said(_ field: SuggestionsField, since start: Int) -> [String] {
    field.host.outputs.dropFirst(start).compactMap { output in
        switch output {
        case let .notice(text): return text
        case let .panel(model?): return model.detail
        default: return nil
        }
    }
}

@Suite(.serialized)
struct TranslateAsYouTypeSwitchConfigAcceptanceTests {
    static func written(_ config: Config) throws -> [String: Any] {
        try #require(JSONSerialization.jsonObject(with: JSONEncoder().encode(config)) as? [String: Any])
    }

    @Test func itIsOnByDefaultAndInAConfigWithoutTheKey() throws {
        #expect(Config.default.translateAsYouType)
        let old = try JSONDecoder().decode(Config.self, from: Data(#"{"candidateLayout": "vertical"}"#.utf8))
        #expect(old.translateAsYouType && old.candidateLayout == .vertical)
    }

    @Test(arguments: [#""yes""#, #""false""#, "0", "1", "null", "[]", #"{"on": false}"#])
    func aValueOfTheWrongTypeReadsAsOnAndTheRestStillLoads(_ value: String) throws {
        let text = #"{"candidateLayout": "vertical", "translateAsYouType": \#(value), "useSelection": false, "maxTokens": 1234}"#
        let config = try JSONDecoder().decode(Config.self, from: Data(text.utf8))
        #expect(config.translateAsYouType, "\(value)")
        #expect(config.candidateLayout == .vertical && !config.useSelection && config.maxTokens == 1234, "\(value)")
    }

    @Test func itIsWrittenOnlyWhenOffAndReadBack() throws {
        var config = Config.default
        #expect(try Self.written(config)[switchKeyName] == nil, "on isn't written")
        config.translateAsYouType = false
        #expect(try Self.written(config)[switchKeyName] as? Bool == false)
        let back = try JSONDecoder().decode(Config.self, from: JSONEncoder().encode(config))
        #expect(!back.translateAsYouType && back == config)
    }
}

@Suite(.serialized, SuggestionsOneAtATime())
struct TranslateAsYouTypeSwitchHoldAcceptanceTests {
    static let hint = "Keep holding"

    static func world(input: Language = .chinese, on: Bool) -> SuggestionsWorld {
        let world = SuggestionsWorld(input: input)
        world.config.translateAsYouType = on
        return world
    }

    static func shift(_ field: SuggestionsField, down: Bool) {
        field.host.modifiers(ModifierChange(key: .modifier(.shift, .left), modifiers: down ? [.shift, .leftShift] : [],
                                            timestamp: field.world.clock.timestamp))
        field.noteTimers()
    }

    static func wait(_ seconds: TimeInterval, _ field: SuggestionsField) {
        field.world.clock.advance(seconds)
        field.fireTimers()
    }

    @Test func onAHoldHintsAtOneSecondAndTogglesAtTwo() async {
        await withInterfaceLanguage("en") {
            let world = Self.world(on: true), field = world.field { $0.suggestions.holdHint = { Self.hint } }
            for turnsOn in [true, false] {
                let before = field.host.outputs.count
                Self.shift(field, down: true)
                Self.wait(0.95, field)
                #expect(said(field, since: before).isEmpty, "no hint before 1 s: \(said(field, since: before))")
                Self.wait(0.1, field)
                #expect(said(field, since: before).contains(Self.hint) && world.translateAsYouType != turnsOn, "the hint, nothing toggled yet")
                Self.wait(0.9, field)
                #expect(world.translateAsYouType != turnsOn, "not before 2 s")
                Self.wait(0.1, field)
                #expect(world.translateAsYouType == turnsOn, "toggled at 2 s")
                Self.shift(field, down: false)
                #expect(world.translateAsYouType == turnsOn && field.host.composer.input == .language(.chinese))
            }
        }
    }

    @Test func aHoldOfTheOldLengthHintsButTogglesNothing() async {
        await withInterfaceLanguage("en") {
            let world = Self.world(on: true), field = world.field { $0.suggestions.holdHint = { Self.hint } }
            let before = field.host.outputs.count
            field.holdShift(for: 1.2)
            Self.wait(2.5, field)
            #expect(said(field, since: before) == [Self.hint], "\(said(field, since: before))")
            #expect(!world.translateAsYouType && field.host.composer.input == .language(.chinese))
        }
    }

    @Test func offAHoldHintsNothingTogglesNothingAndSaysNothing() async {
        await withInterfaceLanguage("en") {
            let world = Self.world(on: false), field = world.field { $0.suggestions.holdHint = { Self.hint } }
            let before = field.host.outputs.count
            Self.shift(field, down: true)
            for _ in 0..<6 {
                Self.wait(0.5, field)
                #expect(!world.translateAsYouType && said(field, since: before).isEmpty, "\(said(field, since: before))")
            }
            Self.shift(field, down: false)
            Self.wait(2.5, field)
            #expect(!world.translateAsYouType && said(field, since: before).isEmpty, "\(said(field, since: before))")
            #expect(field.host.panel == nil && field.document.isEmpty)
            #expect(field.host.composer.input == .language(.chinese), "a hold is no tap: the input as it was")
            field.type("nihao")
            #expect(field.host.preedit == "nihao", "typing goes on as before: \(field)")
        }
    }

    @Test(arguments: [true, false])
    func inCodeAHoldSaysItIsNotAvailableOnlyWhileTheSwitchIsOn(_ on: Bool) async throws {
        try await withInterfaceLanguage("en") {
            let world = Self.world(input: .english, on: on)
            world.addCode("python", packs: [try SuggestionsCodingPacksTests.shipped("python")])
            let field = world.codeField { $0.suggestions.holdHint = { Self.hint } }
            try #require(field.host.composer.coding)
            let before = field.host.outputs.count
            Self.shift(field, down: true)
            for _ in 0..<3 { Self.wait(1.2, field) }
            Self.shift(field, down: false)
            let told = said(field, since: before)
            #expect(told == (on ? ["Translate as You Type isn't available in Code"] : []), "\(told)")
            #expect(!world.translateAsYouType && field.host.composer.input == .code)
        }
    }

    @Test(arguments: [true, false])
    func aTapOfShiftSwitchesTheInputLanguageEitherWay(_ on: Bool) async {
        await withInterfaceLanguage("en") {
            let world = Self.world(on: on), field = world.field { $0.suggestions.holdHint = { Self.hint } }
            let before = field.host.outputs.count
            field.tapShift()
            #expect(field.host.composer.input == .language(.english) && said(field, since: before) == ["English"], "\(said(field, since: before))")
            field.holdShift(for: 0.1)
            #expect(field.host.composer.input == .language(.chinese) && !world.translateAsYouType)
        }
    }

    @Test func theSwitchCountsFromTheNextPressOn() async {
        await withInterfaceLanguage("en") {
            let world = Self.world(on: true), field = world.field()
            world.config.translateAsYouType = false
            field.host.send(.configChanged)
            field.holdShift()
            #expect(!world.translateAsYouType, "switched off: a hold does nothing")
            world.config.translateAsYouType = true
            field.host.send(.configChanged)
            field.holdShift()
            #expect(world.translateAsYouType, "switched on again: a hold turns the mode on")
        }
    }

    @Test func aModeStillOnWhenTheSwitchGoesOffCanBeTurnedOffButNotOnAgain() async {
        await withInterfaceLanguage("en") {
            let world = Self.world(on: true), field = world.field()
            field.holdShift()
            #expect(world.translateAsYouType, "the premise: the mode is on")
            world.config.translateAsYouType = false
            field.holdShift()
            #expect(!world.translateAsYouType, "a hold still turns it off")
            field.holdShift()
            #expect(!world.translateAsYouType, "and doesn't turn it on again")
        }
    }
}

struct TranslateAsYouTypeSwitchStateAcceptanceTests {
    static let always = "com.tencent.xinWeChat", plain = "com.apple.Notes"
    static let english = TranslateMode.Session(target: .english)

    static func config(on: Bool) -> Config {
        var config = Config.default
        config.setOrder([Language.chinese, .english])
        config.setOrder([OutputLanguage.english, .chinese])
        config.appProfiles = [always: AppProfile(translateAlways: true)]
        config.translateAsYouType = on
        return config
    }

    @Test func offTheModeCannotBeEntered() {
        var state = TranslateMode.State()
        let refused = state.enter(last: .english, config: Self.config(on: false))
        #expect(refused == nil && !state.isOn && state.session == nil)
        let entered = state.enter(last: .english, config: Self.config(on: true))
        #expect(entered == Self.english && state.isOn)
    }

    @Test func offAnAppThatTranslatesAlwaysDoesNotTurnItOn() {
        var off = TranslateMode.State()
        _ = off.activated(app: Self.plain, last: nil, config: Self.config(on: false))
        #expect(off.activated(app: Self.always, last: nil, config: Self.config(on: false)) == .unchanged)
        #expect(!off.isOn)
        var on = TranslateMode.State()
        _ = on.activated(app: Self.plain, last: nil, config: Self.config(on: true))
        #expect(on.activated(app: Self.always, last: nil, config: Self.config(on: true)) == .entered(Self.english))
    }

    @Test func offAnAppThatTranslatesAlwaysDoesNotKeepItOn() {
        for (on, wanted) in [(true, TranslateMode.State.Transition.unchanged), (false, .left(Self.english))] {
            var byField = TranslateMode.State()
            _ = byField.activated(app: Self.plain, last: nil, config: Self.config(on: true))
            _ = byField.enter(last: nil, config: Self.config(on: true))
            var byApp = byField
            let field = byField.activated(app: Self.always, last: nil, config: Self.config(on: on))
            let app = byApp.appActivated(Self.always, config: Self.config(on: on))
            #expect(field == wanted && app == wanted, "on \(on): \(field), \(app)")
            #expect(byField.isOn == on && byApp.isOn == on)
        }
    }

    @Test func theProfileKeepsItsOwnChoiceForWhenTheSwitchIsOnAgain() throws {
        let back = try JSONDecoder().decode(Config.self, from: JSONEncoder().encode(Self.config(on: false)))
        #expect(!back.translateAsYouType && back.profile(for: Self.always)?.translateAlways == true)
    }
}

@Suite(.serialized)
struct TranslateAsYouTypeSwitchSyncAcceptanceTests {
    func t(_ minutes: Double) -> Date { SyncRig.t0.addingTimeInterval(minutes * 60) }

    static func value(in rig: SyncRig) throws -> Bool? {
        (try rig.settingsJSON()[switchKeyName] as? [String: Any])?["value"] as? Bool
    }

    @Test func offAndOnAgainBothReachTheOtherMac() throws {
        let rig = try SyncRig()
        let a = try rig.mac("A"), b = try rig.mac("B")
        a.sync(at: t(0))
        b.sync(at: t(1))
        #expect(try a.config().translateAsYouType && b.config().translateAsYouType)
        try a.edit(at: t(2)) { $0.translateAsYouType = false }
        #expect(a.sync(at: t(3)).uploaded == [switchKeyName])
        #expect(try Self.value(in: rig) == false)
        #expect(b.sync(at: t(4)).applied == [switchKeyName])
        #expect(try !b.config().translateAsYouType, "off reached B")
        try b.edit(at: t(5)) { $0.translateAsYouType = true }
        #expect(b.sync(at: t(6)).uploaded == [switchKeyName])
        #expect(try Self.value(in: rig) == true)
        #expect(a.sync(at: t(7)).applied == [switchKeyName])
        #expect(try a.config().translateAsYouType, "on reached A")
        #expect(a.sync(at: t(8)).uploaded.isEmpty && b.sync(at: t(9)).applied.isEmpty, "both settled")
    }

    @Test func aMacThatJoinsTakesWhatIsInICloud() throws {
        for (shared, own) in [(false, true), (true, false)] {
            let rig = try SyncRig()
            let a = try rig.mac("A") { $0.translateAsYouType = shared }
            a.sync(at: t(0))
            let b = try rig.mac("B") { $0.translateAsYouType = own }
            b.sync(at: t(1))
            #expect(try b.config().translateAsYouType == shared, "iCloud says \(shared)")
        }
    }

    @Test func itGoesWithTheSettingsCategory() {
        #expect(ICloudSync.settingsKeys.contains(switchKeyName) && ICloudSync.category(of: switchKeyName) == .settings)
        for on in [true, false] {
            var config = Config.default
            config.translateAsYouType = on
            #expect(ICloudSync.values(of: config, in: [.settings])[switchKeyName] == .bool(on))
        }
    }

    @Test func aValueThatIsNoBoolIsRefused() throws {
        for value: AIConfig.JSONValue in [.string("off"), .number(0), .array([]), .object([:])] {
            #expect(ICloudSync.problem(switchKeyName, value, environment: .init()) == .wrongType, "\(value)")
        }
        let rig = try SyncRig()
        let b = try rig.mac("B") { $0.translateAsYouType = false }
        b.sync(at: t(0))
        var file = try rig.settingsJSON()
        file[switchKeyName] = ["value": "yes", "modified": ICloudSync.dateText(t(5)), "by": "OTHER"]
        file["candidateLayout"] = ["value": "vertical", "modified": ICloudSync.dateText(t(5)), "by": "OTHER"]
        try JSONSerialization.data(withJSONObject: file).write(to: rig.folder.url.appendingPathComponent(ICloudSync.settingsFile))
        let report = b.sync(at: t(6))
        #expect(report.rejected == [switchKeyName: .wrongType] && report.applied == ["candidateLayout"], "\(report.rejected), \(report.applied)")
        #expect(try !b.config().translateAsYouType && b.config().candidateLayout == .vertical)
    }
}

@Suite(.serialized)
struct TranslateAsYouTypeSwitchSettingsAcceptanceTests {
    static func service(_ platform: SettingsPlatform, _ folder: URL, language: String = "en") throws -> (service: SettingsService, url: URL) {
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        let url = folder.appendingPathComponent("config.json")
        try Data(#"{"uiLanguage":"\#(language)"}"#.utf8).write(to: url)
        return (SettingsService(store: SettingsStore(configURL: url), platform: platform,
                                library: PluginLibrary(directory: folder.appendingPathComponent("plugins"))), url)
    }

    static func temporary() -> URL { FileManager.default.temporaryDirectory.appendingPathComponent("translate-switch-\(UUID())") }

    @Test func onTheMacItIsAToggleAmongTheInputSettings() async throws {
        let folder = Self.temporary()
        defer { try? FileManager.default.removeItem(at: folder) }
        for (language, label) in [("en", "Translate as You Type (hold Shift 2 seconds)"), ("zh-Hans", "边打边译（长按 Shift 2 秒）")] {
            let service = try Self.service(.mac, folder, language: language).service
            let document = await withInterfaceLanguage(language) { service.document() }
            let input = try #require(document.sections.first { $0.id == "input" })
            let field = try #require(input.fields.first { $0.id == switchKeyName }, "not in the input section")
            #expect(field.kind == .toggle && field.value == .bool(true))
            #expect(field.label == label && field.help?.contains("Shift") == true, "\(field.label): \(field.help ?? "no help")")
            #expect(document.sections.flatMap(\.fields).filter { $0.id == switchKeyName }.count == 1)
        }
    }

    @Test func windowsOffersItAsTheMacDoes() async throws {
        let folder = Self.temporary()
        defer { try? FileManager.default.removeItem(at: folder) }
        for language in ["en", "zh-Hans"] {
            let mac = try Self.service(.mac, folder, language: language).service
            let (windows, url) = try Self.service(.windows, folder, language: language)
            let (theirs, ours) = await withInterfaceLanguage(language) { (mac.document(), windows.document()) }
            let wanted = try #require(theirs.field(switchKeyName))
            let input = try #require(ours.sections.first { $0.id == "input" })
            let field = try #require(input.fields.first { $0.id == switchKeyName }, "not in the input section")
            #expect(field.kind == .toggle && field.value == .bool(true))
            #expect(field.label == wanted.label && field.help?.contains("Shift") == true, "\(field.label): \(field.help ?? "no help")")
            for on in [false, true] {
                let saved = await withInterfaceLanguage(language) { windows.set(switchKeyName, to: .bool(on)) }
                #expect((try? saved.get()) != nil)
                #expect(try Config.load(from: url).translateAsYouType == on)
                let shown = await withInterfaceLanguage(language) { windows.document().field(switchKeyName)?.value }
                #expect(shown == .bool(on))
            }
        }
    }

    @Test func settingItWritesTheConfig() async throws {
        let folder = Self.temporary()
        defer { try? FileManager.default.removeItem(at: folder) }
        let (service, url) = try Self.service(.mac, folder)
        for on in [false, true] {
            let saved = await withInterfaceLanguage("en") { service.set(switchKeyName, to: .bool(on)) }
            #expect((try? saved.get()) != nil)
            #expect(try Config.load(from: url).translateAsYouType == on)
            let json = try #require(JSONSerialization.jsonObject(with: Data(contentsOf: url)) as? [String: Any])
            #expect(json[switchKeyName] as? Bool == (on ? nil : false), "written only when off: \(json)")
            let shown = await withInterfaceLanguage("en") { service.document().field(switchKeyName)?.value }
            #expect(shown == .bool(on))
        }
    }
}

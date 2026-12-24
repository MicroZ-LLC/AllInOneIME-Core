import Foundation
import Testing
@testable import AllInOneIMECore
import AllInOneIMETestSupport

@Suite(.serialized, FrontContextOn())
struct CloudAutocompleteConsentAcceptanceTests {
    static let environment = AutocompleteTests.assistant(Provider.allCases)

    static func on(_ provider: Provider) -> Config { AutocompleteChatSend.config { $0.provider = provider } }

    static func json(_ config: Config) throws -> [String: Any] {
        AutocompleteChatSend.json(String(decoding: try JSONEncoder().encode(config), as: UTF8.self))
    }

    @Test func r4_turningTheSwitchOnWithTheCloudIsTheConsentAndOffTakesItBack() {
        CloudAutocomplete.onMac {
            var config = AutocompleteChatSend.config { ($0.provider, $0.autocomplete) = (.hosted, false) }
            #expect(!config.cloudAutocompleteAllowed && config.cloudAutocompleteMac == nil)
            config.turnAutocomplete(true)
            #expect(config.autocomplete && config.cloudAutocompleteAllowed && config.cloudAutocompleteMac == CloudAutocomplete.mac)
            config.turnAutocomplete(false)
            #expect(!config.autocomplete && !config.cloudAutocompleteAllowed && config.cloudAutocompleteMac == nil)
        }
    }

    @Test(arguments: Provider.allCases.filter { $0 != .hosted })
    func r4_withAnotherProviderTheSwitchSetsNoMarker(_ provider: Provider) {
        CloudAutocomplete.onMac {
            var config = Self.on(provider)
            config.turnAutocomplete(true)
            #expect(config.autocomplete && config.cloudAutocompleteMac == nil && !config.cloudAutocompleteAllowed)
        }
    }

    @Test func r4_whoHadItOnBeforeTheUpdateHasToTurnItOnAgain() throws {
        try CloudAutocomplete.onMac {
            let old = try JSONDecoder().decode(Config.self, from: Data(#"{"autocomplete":true,"provider":"hosted"}"#.utf8))
            #expect(old.autocomplete && !old.cloudAutocompleteAllowed)
            #expect(Autocomplete.switchState(old, asks: old, signedIn: true)
                == Autocomplete.SwitchState(on: false, available: true, reason: .turnOnAgain))
            var again = old
            again.turnAutocomplete(true)
            #expect(Autocomplete.switchState(again, asks: again, signedIn: true)
                == Autocomplete.SwitchState(on: true, available: true, reason: nil))
        }
    }

    @Test(arguments: [Provider.anthropic, .gemini, .openai, .bedrock, .apple])
    func r4_changingToTheCloudElsewhereIsNoConsent(_ provider: Provider) {
        CloudAutocomplete.onMac {
            var config = Self.on(provider)
            config.turnAutocomplete(true)
            config.provider = .hosted
            #expect(config.autocomplete && !config.cloudAutocompleteAllowed && config.cloudAutocompleteMac == nil)
        }
    }

    @Test func r4_leavingTheCloudTakesTheConsentBack() {
        CloudAutocomplete.onMac {
            var config = CloudAutocomplete.config()
            config.provider = .anthropic
            #expect(config.cloudAutocompleteMac == nil)
            config.provider = .hosted
            #expect(!config.cloudAutocompleteAllowed)
        }
    }

    @Test func r4_aCLIChosenKeepsTheConsent() {
        CloudAutocomplete.onMac {
            var config = CloudAutocomplete.config()
            config.questionBackend = .claudeSession
            #expect(config.cloudAutocompleteAllowed)
        }
    }

    @Test func r4_theMarkerIsWrittenOnlyWhenSetAndReadBack() throws {
        try CloudAutocomplete.onMac {
            #expect(try Self.json(Self.on(.hosted))["cloudAutocompleteMac"] == nil)
            let written = try Self.json(CloudAutocomplete.config())
            #expect(written["cloudAutocompleteMac"] as? String == CloudAutocomplete.mac)
            let back = try JSONDecoder().decode(Config.self, from: try JSONEncoder().encode(CloudAutocomplete.config()))
            #expect(back.cloudAutocompleteAllowed)
            #expect(Config.allKeys.contains("cloudAutocompleteMac"))
            let odd = try JSONDecoder().decode(Config.self, from: Data(#"{"autocomplete":true,"provider":"hosted","cloudAutocompleteMac":true}"#.utf8))
            #expect(odd.autocomplete && !odd.cloudAutocompleteAllowed)
        }
    }

    @Test(arguments: [CloudAutocomplete.otherMac, nil])
    func r4_aFileCopiedToAnotherMacGivesNoConsentThere(_ mac: String?) throws {
        let file = try JSONEncoder().encode(CloudAutocomplete.config())
        try CloudAutocomplete.onMac(mac) {
            let copied = try JSONDecoder().decode(Config.self, from: file)
            #expect(copied.autocomplete && !copied.cloudAutocompleteAllowed)
            #expect(Autocomplete.switchState(copied, asks: copied, signedIn: true).reason == .turnOnAgain)
        }
    }

    @Test func r4_aMacThatCannotBeToldNeverGetsAConsent() {
        CloudAutocomplete.onMac(nil) {
            var config = Self.on(.hosted)
            config.turnAutocomplete(true)
            #expect(config.cloudAutocompleteMac == nil && !config.cloudAutocompleteAllowed)
        }
    }

    @Test func r4_theMarkerNeverGoesToICloudAndNeverComesFromIt() {
        #expect(ICloudSync.neverSynced.contains("cloudAutocompleteMac") && !ICloudSync.settingsKeys.contains("cloudAutocompleteMac"))
        CloudAutocomplete.onMac {
            let world = ICAWorld()
            let a = world.mac("A") { config in
                config.provider = .hosted
                config.turnAutocomplete(true)
                config.maxTokens = 1234
            }
            let b = world.mac("B") { ($0.provider, $0.autocomplete) = (.anthropic, true) }
            a.sync(at: 10)
            b.sync(at: 20)
            #expect(b.config.maxTokens == 1234, "the premise: the run syncs")
            #expect(!world.everything.contains("cloudAutocompleteMac") && !world.everything.contains(CloudAutocomplete.mac))
            #expect(!b.config.cloudAutocompleteAllowed)
            world.put(["cloudAutocompleteMac": CloudAutocomplete.mac, "provider": "hosted", "maxTokens": 2222], at: ICA.t(25))
            b.sync(at: 30)
            #expect(b.config.maxTokens == 2222 && b.config.provider == .hosted, "the premise: the provider syncs")
            #expect(b.config.autocomplete && b.config.cloudAutocompleteMac == nil && !b.config.cloudAutocompleteAllowed)
            a.sync(at: 40)
            #expect(a.config.cloudAutocompleteAllowed, "the Mac where the user chose it keeps it")
        }
    }

    static func change(_ json: String, _ config: Config) throws -> [AIConfig.Row] {
        AIConfig.check(try AIConfig.parse(#"{"changes": [\#(json)]}"#), config: config, environment: environment).rows
    }

    @Test func r4_theAssistantsRowThatTurnsItOnSaysWhereTheTextGoesAndIsTheConsent() throws {
        try CloudAutocomplete.onMac {
            for before in [AutocompleteChatSend.config { ($0.provider, $0.autocomplete) = (.hosted, false) }, Self.on(.hosted)] {
                var config = before
                let rows = try Self.change(#"{"key": "autocomplete", "value": true}"#, config)
                let text = rows.map { $0.text(chinese: false) }.joined()
                #expect(rows.count == 1 && text.hasPrefix("Autocomplete (Beta): off → on. "), "\(text)")
                #expect(text.contains("Each pause sends the text near the caret to AllInOneIME Cloud"), "\(text)")
                let undo = AIConfig.apply(rows.compactMap { $0.edit }, to: &config)
                #expect(config.autocomplete && config.cloudAutocompleteAllowed)
                AIConfig.apply(undo, to: &config)
                #expect(!config.cloudAutocompleteAllowed)
            }
            #expect(try Self.change(#"{"key": "autocomplete", "value": true}"#, CloudAutocomplete.config()).isEmpty, "it is on already")
        }
    }

    @Test func r4_theAssistantsChangeToTheCloudSaysItAndIsTheConsentWhileItIsOn() throws {
        try CloudAutocomplete.onMac {
            var config = Self.on(.anthropic)
            let rows = try Self.change(#"{"key": "provider", "value": "hosted"}"#, config)
            let text = rows.map { $0.text(chinese: false) }.joined()
            #expect(text.contains("Each pause sends the text near the caret to AllInOneIME Cloud"), "\(text)")
            AIConfig.apply(rows.compactMap { $0.edit }, to: &config)
            #expect(config.provider == .hosted && config.cloudAutocompleteAllowed)

            var off = AutocompleteChatSend.config { $0.autocomplete = false }
            AIConfig.apply(try Self.change(#"{"key": "provider", "value": "hosted"}"#, off).compactMap { $0.edit }, to: &off)
            #expect(off.provider == .hosted && off.cloudAutocompleteMac == nil, "with it off nothing was said about it")
        }
    }

    static func changeBoth(to provider: Provider, _ config: Config, keyless: Provider?) throws -> [AIConfig.Row] {
        var environment = environment
        environment.hasKey = { $0 != keyless }
        let changes = #"{"key": "provider", "value": "\#(provider.rawValue)"}, {"key": "autocomplete", "value": true}"#
        return AIConfig.check(try AIConfig.parse(#"{"changes": [\#(changes)]}"#), config: config, environment: environment).rows
    }

    static func autocompleteRow(_ rows: [AIConfig.Row]) throws -> String {
        let named = rows.filter { $0.edit == .autocomplete(true) }
        #expect(named.count == 1, "\(rows)")
        return try #require(named.first).text(chinese: false)
    }

    @Test func r4_whenTheNewAIWaitsForItsKeyTheRowNamesTheCloudThatStays() throws {
        try CloudAutocomplete.onMac {
            var config = Self.off()
            let rows = try Self.changeBoth(to: .gemini, config, keyless: .gemini)
            let text = try Self.autocompleteRow(rows)
            #expect(text.contains("Each pause sends the text near the caret to AllInOneIME Cloud"), "\(text)")
            #expect(!text.contains("Gemini"), "\(text)")
            #expect(rows.contains { $0.status == .needsKey(.gemini) } && !rows.contains { $0.edit == .provider(.gemini) }, "\(rows)")
            var without = config
            AIConfig.apply(rows.compactMap { $0.edit }.filter { $0 != .autocomplete(true) }, to: &without)
            #expect(without.provider == .hosted && without.cloudAutocompleteMac == nil, "only that row is the consent")
            AIConfig.apply(rows.compactMap { $0.edit }, to: &config)
            #expect(config.provider == .hosted && config.autocomplete && config.cloudAutocompleteAllowed)
        }
    }

    @Test func r4_whenTheCloudWaitsForASignInTheRowNamesTheAIThatStays() throws {
        try CloudAutocomplete.onMac {
            var config = AutocompleteChatSend.config { ($0.provider, $0.autocomplete) = (.bedrock, false) }
            let rows = try Self.changeBoth(to: .hosted, config, keyless: .hosted)
            let text = try Self.autocompleteRow(rows)
            #expect(text.contains("Each pause sends the text near the caret to Amazon Bedrock"), "\(text)")
            #expect(!text.contains("AllInOneIME Cloud"), "\(text)")
            #expect(rows.contains { $0.status == .needsKey(.hosted) } && !rows.contains { $0.edit == .provider(.hosted) }, "\(rows)")
            AIConfig.apply(rows.compactMap { $0.edit }, to: &config)
            #expect(config.provider == .bedrock && config.autocomplete && config.cloudAutocompleteMac == nil)
        }
    }

    @Test(arguments: [(Provider.hosted, Provider.gemini, "Gemini"), (.bedrock, .hosted, "AllInOneIME Cloud")])
    func r4_withTheKeyThereTheRowNamesTheNewAI(_ old: Provider, _ new: Provider, _ name: String) throws {
        try CloudAutocomplete.onMac {
            var config = AutocompleteChatSend.config { ($0.provider, $0.autocomplete) = (old, false) }
            let rows = try Self.changeBoth(to: new, config, keyless: nil)
            let text = try Self.autocompleteRow(rows)
            #expect(text.contains("Each pause sends the text near the caret to ") && text.contains(name), "\(text)")
            #expect(!text.contains(old == .hosted ? "AllInOneIME Cloud" : "Bedrock"), "\(text)")
            #expect(rows.contains { $0.edit == .provider(new) } && !rows.contains { $0.status == .needsKey(new) }, "\(rows)")
            AIConfig.apply(rows.compactMap { $0.edit }, to: &config)
            #expect(config.provider == new && config.autocomplete)
            #expect(config.cloudAutocompleteAllowed == (new == .hosted) && (config.cloudAutocompleteMac != nil) == (new == .hosted))
        }
    }

    enum Withdrawn: String, CaseIterable, Sendable {
        case autocompleteOff, noAI

        func change(_ config: inout Config) {
            switch self {
            case .autocompleteOff: config.turnAutocomplete(false)
            case .noAI: config.appProfiles = [ESRig.editor: AppProfile(noAI: true)]
            }
        }
    }

    static func converter(_ stub: StubHTTP, _ config: Locked<Config>, model: ContinuingModel,
                          loadKey: @escaping ChatClient.KeyLoader) -> Converter {
        stub.register(host: CloudAutocomplete.host, CloudAutocomplete.answers(" tomorrow."))
        return Converter(client: BedrockClient(session: stub.session()), loadConfig: { config.withLock { $0 } },
                         loadCredentials: { _ in throw ProviderError.missingKey(.bedrock) }, loadKey: loadKey, loadJargon: { _ in [] },
                         appleModel: model, hasAWSProfile: { _ in false })
    }

    @Test(arguments: Withdrawn.allCases)
    func r4_takenBackWhileTheSignInIsReadNothingLeaves(_ withdrawn: Withdrawn) async {
        await CloudAutocomplete.whileOnMac {
            let config = Locked(initialState: CloudAutocomplete.config()), reads = Locked(initialState: 0)
            let (stub, model) = (StubHTTP(), ContinuingModel { _ in " from this Mac." })
            let converter = Self.converter(stub, config, model: model) { provider, _ in
                guard provider == .hosted else { return nil }
                reads.withLock { $0 += 1 }
                config.withLock { withdrawn.change(&$0) }
                return CloudAutocomplete.session
            }
            await #expect(throws: (any Error).self) {
                try await converter.autocomplete(Autocomplete.Context(before: CloudAutocomplete.draft), app: ESRig.editor)
            }
            #expect(reads.withLock { $0 } > 0, "the premise: the sign-in is read")
            #expect(stub.allRequests.isEmpty && model.requests.isEmpty, "\(withdrawn): \(stub.allRequests.count) sent")
        }
    }

    @Test func r4_withNoSignInItSaysSignedOutAndSendsNothing() async {
        await CloudAutocomplete.whileOnMac {
            let config = Locked(initialState: CloudAutocomplete.config())
            let (stub, model) = (StubHTTP(), ContinuingModel { _ in " from this Mac." })
            let converter = Self.converter(stub, config, model: model) { _, _ in nil }
            await #expect(throws: ProviderError.signedOut) {
                try await converter.autocomplete(Autocomplete.Context(before: CloudAutocomplete.draft), app: ESRig.editor)
            }
            #expect(stub.allRequests.isEmpty && model.requests.isEmpty)
        }
    }

    @Test func r4_anUndoNeverGivesConsent() throws {
        try CloudAutocomplete.onMac {
            let url = TestScratch.temporary("cloud-autocomplete-\(UUID().uuidString).json")
            defer { try? FileManager.default.removeItem(at: url) }
            try Self.on(.hosted).write(to: url)
            #expect(try !Config.load(from: url).cloudAutocompleteAllowed, "the premise: on, and not agreed to")
            let applied = try AIConfig.applying([.provider(.anthropic)], at: url)
            let report = try AIConfig.undoing(applied, at: url)
            let back = try Config.load(from: url)
            #expect(report?.undone == 1 && back.provider == .hosted)
            #expect(!back.cloudAutocompleteAllowed && back.cloudAutocompleteMac == nil)
        }
    }

    struct State: Sendable, CustomTestStringConvertible {
        var name: String
        var config: @Sendable () -> Config
        var asks = true
        var signedIn = true
        var cloud = Autocomplete.CloudState()
        var shows: Autocomplete.SwitchState
        var testDescription: String { name }
    }

    static let off: @Sendable () -> Config = { AutocompleteChatSend.config { ($0.provider, $0.autocomplete) = (.hosted, false) } }
    static let agreed: @Sendable () -> Config = { CloudAutocomplete.config() }
    static let notAgreed: @Sendable () -> Config = { on(.hosted) }

    static let states: [State] = [
        State(name: "no faster AI", config: agreed, asks: false, signedIn: false, shows: .init(on: false, available: false, reason: .noFasterAI)),
        State(name: "off", config: off, shows: .init(on: false, available: true, reason: nil)),
        State(name: "off, signed out", config: off, signedIn: false, shows: .init(on: false, available: true, reason: .signIn)),
        State(name: "on, signed out", config: agreed, signedIn: false, shows: .init(on: false, available: true, reason: .signIn)),
        State(name: "not agreed, signed out", config: notAgreed, signedIn: false, shows: .init(on: false, available: true, reason: .signIn)),
        State(name: "the service said 401", config: agreed, cloud: .init(signedOut: true), shows: .init(on: false, available: true, reason: .signIn)),
        State(name: "not agreed", config: notAgreed, shows: .init(on: false, available: true, reason: .turnOnAgain)),
        State(name: "not agreed, used up", config: notAgreed, cloud: .init(usedUp: true), shows: .init(on: false, available: true, reason: .turnOnAgain)),
        State(name: "on", config: agreed, shows: .init(on: true, available: true, reason: nil)),
        State(name: "used up", config: agreed, cloud: .init(usedUp: true), shows: .init(on: true, available: true, reason: .usedUp)),
        State(name: "off, used up", config: off, cloud: .init(usedUp: true), shows: .init(on: false, available: true, reason: nil)),
        State(name: "a key of the user's own", config: { on(.anthropic) }, signedIn: false, cloud: .init(signedOut: true, usedUp: true),
              shows: .init(on: true, available: true, reason: nil)),
        State(name: "Apple", config: { on(.apple) }, signedIn: false, shows: .init(on: true, available: true, reason: nil)),
    ]

    @Test(arguments: states)
    func r3r4r6u2_whatTheSwitchShows(_ state: State) {
        CloudAutocomplete.onMac {
            let config = state.config()
            let shown = Autocomplete.switchState(config, asks: state.asks ? config : nil, signedIn: state.signedIn, cloud: state.cloud)
            #expect(shown == state.shows, "\(shown)")
        }
    }

    static func signedInLater(_ first: Config, _ change: (inout Config) -> Void = { _ in }) -> CloudAutocompleteRig {
        let rig = CloudAutocompleteRig(first, key: nil)
        rig.key.withLock { $0 = CloudAutocomplete.session }
        rig.store.cloudAccountChanged()
        rig.edit(change)
        return rig
    }

    static func state(_ rig: CloudAutocompleteRig) -> Autocomplete.SwitchState {
        let config = rig.config.withLock { $0 }
        return Autocomplete.switchState(config, asks: config, signedIn: true, cloud: rig.store.cloudState())
    }

    @Test func u2_theSignInFromTheSwitchTurnsItOnWithoutAnotherClick() async {
        await withInterfaceLanguage("en") {
            CloudAutocomplete.onMac {
                for first in [Self.off(), Self.notAgreed()] {
                    let rig = Self.signedInLater(first) { $0.turnAutocomplete(true) }
                    #expect(Self.state(rig) == .init(on: true, available: true, reason: nil))
                    rig.write()
                    #expect(rig.paths == ["/complete"] && rig.host.ghost == " tomorrow at noon.")
                }
            }
        }
    }

    @Test func u2_anyOtherSignInTurnsNothingOn() async {
        await withInterfaceLanguage("en") {
            CloudAutocomplete.onMac {
                let off = Self.signedInLater(Self.off())
                #expect(Self.state(off) == .init(on: false, available: true, reason: nil))
                off.expectSilence("off, signed in elsewhere")
                let hadItOn = Self.signedInLater(Self.agreed()) { $0.cloudAutocompleteMac = nil }
                #expect(Self.state(hadItOn) == .init(on: false, available: true, reason: .turnOnAgain))
                hadItOn.expectSilence("on before the session ended, signed in elsewhere")
                hadItOn.edit { _ in }
                hadItOn.writeInANewField("3+5=")
                #expect(hadItOn.host.ghost == "8" && hadItOn.requests.isEmpty, "the sums in gray stay")
            }
        }
    }
}

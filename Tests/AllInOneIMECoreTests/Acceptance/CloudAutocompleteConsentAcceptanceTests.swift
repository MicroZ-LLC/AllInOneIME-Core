import Foundation
import Testing
@testable import AllInOneIMECore
import AllInOneIMETestSupport

@Suite(.serialized, FrontContextOn())
struct CloudAutocompleteConsentAcceptanceTests {
    static let environment = AutocompleteTests.assistant(Provider.allCases)

    static func on(_ provider: Provider) -> Config {
        AutocompleteChatSend.config { ($0.provider, $0.cloudAutocompleteMac) = (provider, nil) }
    }

    static func json(_ config: Config) throws -> [String: Any] {
        AutocompleteChatSend.json(String(decoding: try JSONEncoder().encode(config), as: UTF8.self))
    }

    static func off(_ provider: Provider) -> Config {
        AutocompleteChatSend.config { ($0.provider, $0.autocomplete, $0.cloudAutocompleteMac) = (provider, false, nil) }
    }

    @Test(arguments: Provider.allCases, [true, false])
    func l1l3_turningTheSwitchOnIsTheYesWhateverTheCommandsUseAndOffTakesItBack(_ provider: Provider, behindACLI: Bool) {
        CloudAutocomplete.onMac {
            var config = Self.off(provider)
            if behindACLI { config.questionBackend = .claudeSession }
            let ai = config.ai
            #expect(!config.cloudAutocompleteAllowed && config.cloudAutocompleteMac == nil)
            config.turnAutocomplete(true)
            #expect(config.autocomplete && config.cloudAutocompleteAllowed && config.cloudAutocompleteMac == CloudAutocomplete.mac)
            #expect(config.provider == provider && config.ai == ai, "the AI of the commands stays")
            config.turnAutocomplete(false)
            #expect(!config.autocomplete && !config.cloudAutocompleteAllowed && config.cloudAutocompleteMac == nil)
            #expect(config.provider == provider && config.ai == ai)
        }
    }

    @Test(arguments: Provider.allCases)
    func l3_whoHadItOnBeforeTheUpdateHasToTurnItOnAgain(_ provider: Provider) throws {
        try CloudAutocomplete.onMac {
            let old = try JSONDecoder().decode(Config.self, from: Data(#"{"autocomplete":true,"provider":"\#(provider.rawValue)"}"#.utf8))
            #expect(old.autocomplete && old.provider == provider && !old.cloudAutocompleteAllowed)
            #expect(Autocomplete.switchState(old, signedIn: true) == Autocomplete.SwitchState(on: false, available: true, reason: .turnOnAgain))
            var again = old
            again.turnAutocomplete(true)
            #expect(Autocomplete.switchState(again, signedIn: true) == Autocomplete.SwitchState(on: true, available: true, reason: nil))
        }
    }

    @Test(arguments: Provider.allCases, Provider.allCases)
    func l3_anotherAINeitherGivesNorTakesTheYes(_ from: Provider, _ to: Provider) {
        CloudAutocomplete.onMac {
            var agreed = CloudAutocomplete.config { $0.provider = from }, notAgreed = Self.on(from)
            #expect(agreed.cloudAutocompleteAllowed && !notAgreed.cloudAutocompleteAllowed, "the premise")
            let changes: [(inout Config) -> Void] = [
                { $0.provider = to }, { $0.ai = .cli(.codex) }, { $0.questionBackend = .claudeSession }, { $0.ai = .provider(to) },
                { AIConfig.apply([.provider(from)], to: &$0) },
            ]
            for change in changes {
                change(&agreed)
                change(&notAgreed)
                #expect(agreed.autocomplete && agreed.cloudAutocompleteMac == CloudAutocomplete.mac && agreed.cloudAutocompleteAllowed)
                #expect(notAgreed.autocomplete && notAgreed.cloudAutocompleteMac == nil && !notAgreed.cloudAutocompleteAllowed)
            }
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
            #expect(Autocomplete.switchState(copied, signedIn: true).reason == .turnOnAgain)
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
            for before in Provider.allCases.flatMap({ [Self.off($0), Self.on($0)] }) {
                var config = before
                let rows = try Self.change(#"{"key": "autocomplete", "value": true}"#, config)
                let text = rows.map { $0.text(chinese: false) }.joined()
                #expect(rows.count == 1 && text.hasPrefix("Autocomplete (Beta): off → on. "), "\(text)")
                #expect(text.contains("Each pause sends the text near the caret to AllInOneIME Cloud"), "\(text)")
                let undo = AIConfig.apply(rows.compactMap { $0.edit }, to: &config)
                #expect(config.autocomplete && config.cloudAutocompleteAllowed && config.provider == before.provider)
                AIConfig.apply(undo, to: &config)
                #expect(!config.cloudAutocompleteAllowed)
            }
            #expect(try Self.change(#"{"key": "autocomplete", "value": true}"#, CloudAutocomplete.config()).isEmpty, "it is on already")
        }
    }

    @Test(arguments: Provider.allCases.filter { $0 != .hosted })
    func l3_theAssistantsChangeToTheCloudIsNoYes(_ provider: Provider) throws {
        try CloudAutocomplete.onMac {
            for before in [Self.on(provider), Self.off(provider)] {
                var config = before
                let rows = try Self.change(#"{"key": "provider", "value": "hosted"}"#, config)
                let text = rows.map { $0.text(chinese: false) }.joined()
                #expect(!text.contains("caret") && !text.contains("utocomplete"), "\(text)")
                AIConfig.apply(rows.compactMap { $0.edit }, to: &config)
                #expect(config.provider == .hosted && config.autocomplete == before.autocomplete && config.cloudAutocompleteMac == nil)
            }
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
            var config = Self.off(.hosted)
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

    @Test(arguments: [(Provider.hosted, Provider.gemini, nil as Provider?), (.bedrock, .hosted, nil), (.bedrock, .hosted, .hosted), (.apple, .openai, nil)])
    func l1_whateverAIComesWithItTheRowNamesTheCloud(_ old: Provider, _ new: Provider, _ keyless: Provider?) throws {
        try CloudAutocomplete.onMac {
            var config = Self.off(old)
            let rows = try Self.changeBoth(to: new, config, keyless: keyless)
            let text = try Self.autocompleteRow(rows)
            #expect(text.contains("Each pause sends the text near the caret to AllInOneIME Cloud"), "\(text)")
            #expect(!text.contains("Gemini") && !text.contains("Bedrock") && !text.contains("OpenAI"), "\(text)")
            #expect(rows.contains { $0.edit == .provider(new) } == (keyless == nil), "\(rows)")
            AIConfig.apply(rows.compactMap { $0.edit }, to: &config)
            #expect(config.provider == (keyless == nil ? new : old) && config.autocomplete && config.cloudAutocompleteAllowed)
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
        var signedIn = true
        var cloud = Autocomplete.CloudState()
        var shows: Autocomplete.SwitchState
        var testDescription: String { name }
    }

    static let isOff: @Sendable () -> Config = { off(.hosted) }
    static let agreed: @Sendable () -> Config = { CloudAutocomplete.config() }
    static let notAgreed: @Sendable () -> Config = { on(.hosted) }

    static let states: [State] = [
        State(name: "off", config: isOff, shows: .init(on: false, available: true, reason: nil)),
        State(name: "off, signed out", config: isOff, signedIn: false, shows: .init(on: false, available: true, reason: .signIn)),
        State(name: "on, signed out", config: agreed, signedIn: false, shows: .init(on: false, available: true, reason: .signIn)),
        State(name: "not agreed, signed out", config: notAgreed, signedIn: false, shows: .init(on: false, available: true, reason: .signIn)),
        State(name: "the service said 401", config: agreed, cloud: .init(signedOut: true), shows: .init(on: false, available: true, reason: .signIn)),
        State(name: "not agreed", config: notAgreed, shows: .init(on: false, available: true, reason: .turnOnAgain)),
        State(name: "not agreed, used up", config: notAgreed, cloud: .init(usedUp: true), shows: .init(on: false, available: true, reason: .turnOnAgain)),
        State(name: "on", config: agreed, shows: .init(on: true, available: true, reason: nil)),
        State(name: "used up", config: agreed, cloud: .init(usedUp: true), shows: .init(on: true, available: true, reason: .usedUp)),
        State(name: "off, used up", config: isOff, cloud: .init(usedUp: true), shows: .init(on: false, available: true, reason: nil)),
    ]

    @Test(arguments: states)
    func r3r4r6u2_whatTheSwitchShows(_ state: State) {
        CloudAutocomplete.onMac {
            for provider in Provider.allCases {
                for behindACLI in [true, false] {
                    var config = state.config()
                    config.provider = provider
                    if behindACLI { config.questionBackend = .claudeSession }
                    let shown = Autocomplete.switchState(config, signedIn: state.signedIn, cloud: state.cloud)
                    #expect(shown == state.shows, "\(provider), a CLI \(behindACLI): \(shown)")
                }
            }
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
        return Autocomplete.switchState(config, signedIn: true, cloud: rig.store.cloudState())
    }

    @Test func u2_theSignInFromTheSwitchTurnsItOnWithoutAnotherClick() async {
        await withInterfaceLanguage("en") {
            CloudAutocomplete.onMac {
                for first in [Self.isOff(), Self.notAgreed()] {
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
                let off = Self.signedInLater(Self.isOff())
                #expect(Self.state(off) == .init(on: false, available: true, reason: nil))
                off.expectSilence("off, signed in elsewhere")
                let hadItOn = Self.signedInLater(Self.agreed()) { $0.cloudAutocompleteMac = nil }
                #expect(Self.state(hadItOn) == .init(on: false, available: true, reason: .turnOnAgain))
                hadItOn.expectSilence("on before the session ended, signed in elsewhere")
                hadItOn.edit { _ in }
                hadItOn.writeInANewField("3+5=")
                #expect(hadItOn.host.ghost == "→ 8" && hadItOn.requests.isEmpty, "the sums in gray stay")
            }
        }
    }
}

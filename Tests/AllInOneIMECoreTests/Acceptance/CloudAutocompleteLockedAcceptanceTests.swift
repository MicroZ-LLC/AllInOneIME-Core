import Foundation
#if canImport(FoundationNetworking)
import FoundationNetworking
#endif
import Testing
@testable import AllInOneIMECore
import AllInOneIMETestSupport

@Suite(.serialized, FrontContextOn())
struct CloudAutocompleteLockedAcceptanceTests {
    struct Commands: Sendable, CustomTestStringConvertible {
        let provider: Provider
        let cli: SessionAgent?
        var testDescription: String { "\(provider)" + (cli.map { " behind \($0)" } ?? "") }

        func choose(_ config: inout Config) {
            config.provider = provider
            if let cli { config.ai = .cli(cli) }
        }
    }

    static let commands = Provider.allCases.flatMap { provider in
        [Commands(provider: provider, cli: nil), Commands(provider: provider, cli: .claude), Commands(provider: provider, cli: .codex)]
    }

    static let inAField = Provider.allCases.map { Commands(provider: $0, cli: nil) } + [Commands(provider: .bedrock, cli: .claude)]

    static let secrets = ["AKIDNOTAREALONE", "not-a-real-aws-secret", "not-a-real-aws-token", "not-a-real-own-key"]

    final class Asked: Sendable {
        let read = Locked<[String]>(initialState: [])
        let stub = StubHTTP()
        let model = ContinuingModel { _ in " from this Mac." }

        func converter(signedIn: Bool = true, _ config: @escaping @Sendable () -> Config) -> Converter {
            stub.register(host: CloudAutocomplete.host, CloudAutocomplete.answers(" tomorrow at noon."))
            let read = read, own = CloudAutocompleteLockedAcceptanceTests.secrets
            return Converter(
                client: BedrockClient(session: stub.session()), loadConfig: config,
                loadCredentials: { profile in
                    read.withLock { $0.append("AWS credentials of \(profile)") }
                    return AWSSharedConfig.Resolved(credentials: AWSCredentials(accessKeyId: own[0], secretAccessKey: own[1], sessionToken: own[2]),
                                                    region: nil)
                },
                loadKey: { provider, _ in
                    if provider == .hosted { return signedIn ? CloudAutocomplete.session : nil }
                    read.withLock { $0.append("the key of \(provider)") }
                    return own[3]
                },
                loadJargon: { _ in [] }, appleModel: model, hasAWSProfile: { _ in true })
        }

        func expectNoOtherAI(sourceLocation: SourceLocation = #_sourceLocation) {
            let read = read.withLock { $0 }
            #expect(read.isEmpty && model.requests.isEmpty, "\(read), this Mac's model \(model.requests.count)", sourceLocation: sourceLocation)
        }
    }

    static func everything(in request: URLRequest) -> String {
        let headers = (request.allHTTPHeaderFields ?? [:]).map { "\($0.key): \($0.value)" }
        return ([request.url?.absoluteString ?? ""] + headers + [RedactionTests.body(request)]).joined(separator: "\n")
    }

    @Test(arguments: commands)
    func l1_theRequestGoesToTheCloudAloneAndNoOtherAIsSecretIsReadOrSent(_ commands: Commands) async throws {
        try await CloudAutocomplete.whileOnMac {
            let config = CloudAutocomplete.config(commands.choose), asked = Asked()
            let answer = try await asked.converter { config }.autocomplete(Autocomplete.Context(before: CloudAutocomplete.draft), app: ESRig.editor)
            #expect(answer.text == " tomorrow at noon." && answer.route == .cloud(.hosted))
            #expect(asked.stub.allRequests.map { $0.url?.absoluteString } == [HostedService.baseURL + "/complete"])
            asked.expectNoOtherAI()
            let request = try #require(asked.stub.allRequests.first), sent = Self.everything(in: request)
            #expect(request.value(forHTTPHeaderField: "Authorization") == "Bearer " + CloudAutocomplete.session)
            #expect(!Self.secrets.contains { sent.contains($0) } && !sent.lowercased().contains("x-amz"), "\(sent)")
        }
    }

    static func rig(_ commands: Commands, key: String? = CloudAutocomplete.session, app: String = ESRig.editor, focused: Bool = true,
                    _ change: (inout Config) -> Void = { _ in }) -> CloudAutocompleteRig {
        let rig = CloudAutocompleteRig(CloudAutocomplete.config {
            commands.choose(&$0)
            change(&$0)
        }, key: key, app: app, focused: focused)
        rig.ownKey.withLock { $0 = "test-key-not-a-real-one" }
        return rig
    }

    @Test(arguments: commands)
    func l1_inAFieldTheCloudIsAskedToo(_ commands: Commands) async {
        await withInterfaceLanguage("en") {
            CloudAutocomplete.onMac {
                let rig = Self.rig(commands)
                rig.write()
                #expect(rig.requests.map { $0.url?.host } == [CloudAutocomplete.host] && rig.paths == ["/complete"])
                #expect(rig.host.ghost == " tomorrow at noon." && rig.model.requests.isEmpty)
            }
        }
    }

    enum Closed: String, CaseIterable, Sendable {
        case noYes, yesOfAnotherMac, signedOut

        var key: String? { self == .signedOut ? nil : CloudAutocomplete.session }

        func change(_ config: inout Config) {
            switch self {
            case .noYes: config.cloudAutocompleteMac = nil
            case .yesOfAnotherMac: config.cloudAutocompleteMac = CloudAutocomplete.otherMac
            case .signedOut: break
            }
        }
    }

    @Test(arguments: Closed.allCases, inAField)
    func l2l3_withoutTheYesOfThisMacOrTheSignInNothingIsSent(_ closed: Closed, _ commands: Commands) async {
        await withInterfaceLanguage("en") {
            CloudAutocomplete.onMac {
                Self.rig(commands, key: closed.key, closed.change).expectSilence("\(closed), \(commands)")
            }
        }
        await CloudAutocomplete.whileOnMac {
            let config = CloudAutocomplete.config {
                commands.choose(&$0)
                closed.change(&$0)
            }
            let asked = Asked()
            await #expect(throws: (any Error).self) {
                try await asked.converter(signedIn: closed != .signedOut) { config }
                    .autocomplete(Autocomplete.Context(before: CloudAutocomplete.draft), app: ESRig.editor)
            }
            #expect(asked.stub.allRequests.isEmpty, "\(asked.stub.allRequests.count) sent")
            asked.expectNoOtherAI()
        }
    }

    @Test(arguments: Provider.allCases)
    func l3_afterAnotherAIIsChosenTheCloudIsStillAskedAndANoStaysANo(_ provider: Provider) async {
        await withInterfaceLanguage("en") {
            CloudAutocomplete.onMac {
                let agreed = Self.rig(Commands(provider: .hosted, cli: nil))
                agreed.edit { $0.provider = provider }
                agreed.writeInANewField()
                #expect(agreed.paths == ["/complete"] && agreed.model.requests.isEmpty)
                let not = Self.rig(Commands(provider: .bedrock, cli: nil)) { $0.cloudAutocompleteMac = nil }
                not.edit { $0.provider = provider }
                not.expectSilence("no yes, now \(provider)")
            }
        }
    }

    @Test(arguments: ["bedrock", "anthropic", "apple"])
    func l3_whoHadItOnWithAnotherAISeesTurnOnAgainAndNothingIsSent(_ provider: String) async throws {
        var before = try JSONDecoder().decode(Config.self, from: Data(#"{"autocomplete":true,"provider":"\#(provider)","uiLanguage":"en"}"#.utf8))
        before.setOrder([Language.english])
        let old = before
        await withInterfaceLanguage("en") {
            CloudAutocomplete.onMac {
                let rig = CloudAutocompleteRig(old)
                rig.ownKey.withLock { $0 = "test-key-not-a-real-one" }
                #expect(Autocomplete.switchState(old, signedIn: true) == .init(on: false, available: true, reason: .turnOnAgain))
                rig.expectSilence("on before the update with \(provider)")
                rig.edit { $0.turnAutocomplete(true) }
                rig.writeInANewField()
                #expect(rig.paths == ["/complete"], "turned on again it works, and \(provider) stays")
                #expect(rig.config.withLock { $0.provider.rawValue } == provider)
            }
        }
    }

    enum Private: String, CaseIterable, Sendable { case passwordField, noAIInThisApp, secureInput }

    @Test(arguments: Private.allCases, inAField)
    func l1_inAPrivateFieldNothingIsSentWhateverTheCommandsUse(_ place: Private, _ commands: Commands) async {
        await withInterfaceLanguage("en") {
            CloudAutocomplete.onMac {
                let rig = Self.rig(commands, focused: false) {
                    if place == .noAIInThisApp { $0.appProfiles = [ESRig.editor: AppProfile(noAI: true)] }
                }
                rig.host.passwordField = place == .passwordField
                rig.secureInput.withLock { $0 = place == .secureInput }
                rig.focus()
                rig.expectSilence("\(place), \(commands)", noFieldRead: place != .passwordField)
            }
        }
    }
}

import AllInOneIMETestSupport
import Foundation
#if canImport(FoundationNetworking)
import FoundationNetworking
#endif
import Testing
@testable import AllInOneIMECore

struct HostedRig {
    static let config = #""provider": "hosted""#
    let http = StubHTTP()
    let settings: SettingsRig

    init(_ members: String = config, code: String? = "c0de", remaining: [Int] = [150], secrets: APIKeys.Keychain = .inMemory()) throws {
        settings = try SettingsRig(members, secrets: secrets)
        settings.service.keySource = { APIKeys.source($0) }
        http.register(host: HostedService.authDomain, Self.answer(#"{"id_token": "an-id-token"}"#))
        let accounts = remaining.map { left in
            Self.answer(#"{"token": "a.session.token", "email": "li@example.com", "freeLimit": 200, "freeRemaining": \#(left), "credits": 0, "plan": "free"}"#)
        }
        http.register(host: HostedService.host ?? "", accounts)
        settings.service.hosted = HostedSettings(browser: { url, accept in
            guard let code else { throw URLError(.cancelled) }
            let items = URLComponents(url: url, resolvingAgainstBaseURL: false)?.queryItems
            let state = items?.first { $0.name == "state" }?.value ?? ""
            for sent in ["not-" + state, state] {
                guard let back = URL(string: "\(HostedService.redirectURI)?code=\(code)&state=\(sent)") else { continue }
                #expect(accept(back) == (sent == state))
            }
        }, open: { url in Issue.record("opened \(url)") }, session: http.session())
    }

    static func answer(_ json: String) -> StubURLProtocol.Response {
        StubURLProtocol.Response(status: 200, headers: ["Content-Type": "application/json"], chunks: [Data(json.utf8)])
    }
}

@Suite(MemorySecrets())
struct SettingsHostedTests {
    @Test(arguments: [false, true])
    func windowsOffersTheCloudOnlyWhenTheEngineSignsIn(given: Bool) throws {
        let rig = try HostedRig(#""provider": "anthropic""#)
        if !given { rig.settings.service.hosted = nil }
        #expect(rig.settings.offered("provider").contains("hosted") == given)
        #expect(rig.settings.offered("provider").contains("anthropic"))
        #expect(rig.settings.ids.isDisjoint(with: ["hosted.account", "hosted.usage"]))
        #expect(rig.settings.set("provider", .string("hosted"))?.code == (given ? nil : .badValue))
        #expect(rig.settings.ids.contains("hosted.account") == given)
        #expect(rig.http.allRequests.isEmpty)
    }

    @Test func signedOutThereIsOnlyTheSignIn() async throws {
        let rig = try HostedRig()
        #expect(rig.settings.field("hosted.account")?.actions == ["signIn"])
        #expect(!rig.settings.ids.contains("hosted.usage"))
        #expect(await rig.settings.perform("hosted.account", "signOut")?.code == .notChangeable)
        #expect(await rig.settings.perform("hosted.usage", "refresh")?.code == .unknownField)
        #expect(rig.http.allRequests.isEmpty)
    }

    @Test func signingInShowsTheAccountAndSigningOutTakesItAway() async throws {
        let rig = try HostedRig(remaining: [150, 149])
        let before = rig.settings.service.revision
        #expect(await rig.settings.perform("hosted.account", "signIn") == nil)
        #expect(rig.settings.service.revision > before)
        #expect(rig.settings.field("hosted.account")?.actions == ["signOut"])
        let usage = try #require(rig.settings.field("hosted.usage"))
        #expect(usage.actions == ["refresh"] && usage.help?.contains("150") == true && usage.help?.contains("200") == true)
        #expect(await rig.settings.perform("hosted.usage", "refresh") == nil)
        #expect(rig.settings.field("hosted.usage")?.help?.contains("149") == true)
        let document = String(decoding: try JSONEncoder().encode(rig.settings.service.document()), as: UTF8.self)
        #expect(!document.contains("a.session.token") && !document.contains("an-id-token"))
        #expect(await rig.settings.perform("hosted.account", "signOut") == nil)
        #expect(rig.settings.field("hosted.account")?.actions == ["signIn"] && !rig.settings.ids.contains("hosted.usage"))
        #expect(rig.http.requests(host: HostedService.host ?? "").map { $0.url?.path } == ["/login", "/me"])
    }

    @Test func aSignInThatDoesNotComeBackIsAProblem() async throws {
        let rig = try HostedRig(code: nil)
        let problem = try #require(await rig.settings.perform("hosted.account", "signIn"))
        #expect(problem.code == .failed && problem.field == "hosted.account" && !problem.message.isEmpty)
        #expect(rig.settings.field("hosted.account")?.actions == ["signIn"])
        #expect(rig.http.allRequests.isEmpty)
    }

    @Test(arguments: ["signIn", "refresh"])
    func askingTheServerTakesAWhile(name: String) {
        #expect(SettingsService.takesAWhile(SettingsAction(field: "hosted.account", name: name)))
    }
}

final class HostedServerStub: URLProtocol, @unchecked Sendable {
    enum Reply: Sendable { case waits, fails, refuses, answers }

    static let state = Locked<(reply: Reply, asked: Int)>(initialState: (.waits, 0))
    static var asked: Int { state.withLock { $0.asked } }

    static func session(_ reply: Reply) -> URLSession {
        state.withLock { $0 = (reply, 0) }
        let configuration = URLSessionConfiguration.ephemeral
        configuration.protocolClasses = [HostedServerStub.self]
        return URLSession(configuration: configuration)
    }

    static func now(_ reply: Reply) { state.withLock { $0.reply = reply } }

    override class func canInit(with request: URLRequest) -> Bool { true }
    override class func canonicalRequest(for request: URLRequest) -> URLRequest { request }

    override func startLoading() {
        let isSecond = request.value(forHTTPHeaderField: "X-AIO-Attempt") == "second"
        let reply = Self.state.withLock { state -> Reply in
            if !isSecond { state.asked += 1 }
            return state.reply
        }
        guard reply != .waits else { return }
        guard reply != .fails, let url = request.url,
              let response = HTTPURLResponse(url: url, statusCode: reply == .refuses ? 401 : 200, httpVersion: "HTTP/1.1", headerFields: [:]) else {
            client?.urlProtocol(self, didFailWithError: URLError(.notConnectedToInternet))
            return
        }
        client?.urlProtocol(self, didReceive: response, cacheStoragePolicy: .notAllowed)
        client?.urlProtocol(self, didLoad: Data(#"{"freeLimit": 200, "freeRemaining": 149, "credits": 0, "plan": "free"}"#.utf8))
        client?.urlProtocolDidFinishLoading(self)
    }

    override func stopLoading() {}
}

@Suite(.serialized, MemorySecrets())
struct SettingsHostedRefreshTests {
    func signedIn(_ session: URLSession, secrets: APIKeys.Keychain = .inMemory()) async throws -> (SettingsRig, HostedSettings) {
        let rig = try HostedRig(secrets: secrets)
        try #require(await rig.settings.perform("hosted.account", "signIn") == nil)
        let hosted = HostedSettings(browser: { _, _ in throw URLError(.cancelled) }, open: { _ in }, session: session)
        rig.settings.service.hosted = hosted
        return (rig.settings, hosted)
    }

    func eventually(_ holds: () -> Bool) async throws -> Bool {
        let deadline = Date().addingTimeInterval(10)
        while !holds() {
            guard Date() < deadline else { return false }
            try await Task.sleep(nanoseconds: 10_000_000)
        }
        return true
    }

    @Test func aCancelledRefreshLeavesNoErrorAndTheNextLookLoadsTheAccount() async throws {
        let session = HostedServerStub.session(.waits)
        defer { session.invalidateAndCancel() }
        let (rig, hosted) = try await signedIn(session)
        _ = rig.service.document()
        try #require(try await eventually { HostedServerStub.asked == 1 })
        let run = Task { await rig.perform("hosted.usage", "refresh") }
        try #require(try await eventually { HostedServerStub.asked == 2 })
        #expect(hosted.shown.loading)
        #expect(SettingsRig.problem(rig.service.performNow(SettingsAction(field: "hosted.usage", name: "cancel"))) == nil)
        #expect(await run.value?.code == .cancelled)
        #expect(try await eventually { !hosted.shown.loading })
        #expect(hosted.shown.error == nil && hosted.shown.account == nil)
        HostedServerStub.now(.answers)
        #expect(rig.field("hosted.usage")?.status == nil)
        #expect(try await eventually { rig.field("hosted.usage")?.help?.contains("149") == true })
        #expect(HostedServerStub.asked == 3 && rig.field("hosted.usage")?.status == nil)
    }

    @Test func aFailedRefreshShowsItsErrorAndACancelledOneKeepsIt() async throws {
        let session = HostedServerStub.session(.fails)
        defer { session.invalidateAndCancel() }
        let (rig, hosted) = try await signedIn(session)
        let problem = try #require(await rig.perform("hosted.usage", "refresh"))
        #expect(problem.code == .failed && !problem.message.isEmpty)
        #expect(try await eventually { !hosted.shown.loading && HostedServerStub.asked == 2 })
        #expect(rig.field("hosted.usage")?.status == problem.message)
        HostedServerStub.now(.waits)
        try APIKeys.save("a.session.token", for: .hosted)
        let refresh = Task { await hosted.refresh() }
        try #require(try await eventually { HostedServerStub.asked == 3 })
        refresh.cancel()
        _ = await refresh.value
        #expect(!hosted.shown.loading && rig.field("hosted.usage")?.status == problem.message)
    }

    @Test func anAnswerAskedForBeforeTheSignOutIsNotShown() async throws {
        let http = StubHTTP(), held = Locked<StubURLProtocol?>(initialState: nil)
        http.answers { _, loading in
            held.withLock { $0 = loading }
            return true
        }
        let (rig, hosted) = try await signedIn(http.session())
        _ = rig.service.document()
        try #require(try await eventually { held.withLock { $0 } != nil })
        #expect(await rig.perform("hosted.account", "signOut") == nil)
        let revision = rig.service.revision
        held.withLock { $0 }?.load(HostedRig.answer(#"{"email": "old@example.com", "freeLimit": 200, "freeRemaining": 9, "credits": 0, "plan": "free"}"#))
        #expect(try await eventually { rig.service.revision > revision })
        #expect(hosted.shown.account == nil && rig.field("hosted.account")?.actions == ["signIn"])
    }

    @Test func anEndedSignInWhoseTokenCantBeRemovedIsAskedAboutOnce() async throws {
        let session = HostedServerStub.session(.refuses)
        defer { session.invalidateAndCancel() }
        var secrets = APIKeys.Keychain.inMemory()
        secrets.delete = { _ in .failed(5) }
        let (rig, hosted) = try await signedIn(session, secrets: secrets)
        _ = rig.service.document()
        try #require(try await eventually { HostedServerStub.asked >= 1 && !hosted.shown.loading })
        #expect(rig.field("hosted.account")?.actions == ["signOut"] && hosted.shown.account == nil)
        #expect(!hosted.shown.loading)
        try await Task.sleep(nanoseconds: 100_000_000)
        #expect(HostedServerStub.asked == 1)
    }
}

enum NoAWSFiles {
    static let environment: [String: String] = {
        let none = TestScratch.temporary("no-aws-\(UUID().uuidString)").path
        return ["AWS_CONFIG_FILE": none, "AWS_SHARED_CREDENTIALS_FILE": none]
    }()
}

@Suite(MemorySecrets(environment: NoAWSFiles.environment))
struct SettingsCommandLineToolTests {
    @Test(arguments: [(ClaudeSession.Availability.ready, AIStatus.signedIn), (.signedOut, .signedOut), (.notInstalled, .notInstalled(program: "claude")),
                      (.cannotStart, .cannotStart), (.unknown, .unknown)])
    func windowsOffersTheCommandLineToolsWithTheirState(claude: ClaudeSession.Availability, status: AIStatus) throws {
        let rig = try SettingsRig(#""provider": "anthropic""#)
        rig.service.sessionAvailability = { [.claude: claude, .codex: .ready] }
        let choices = rig.choices("provider")
        func note(_ id: String) -> String? { choices.first { $0.value == .string(id) }?.note }
        UIText.$scopedLanguage.withValue("en") {
            #expect(note("claudeSession") == status.text && note("codexSession") == AIStatus.signedIn.text)
        }
        #expect(choices.allSatisfy { $0.note?.isEmpty == false }, "\(choices)")
        #expect(!choices.contains { [.string("antigravitySession"), .string("kiroSession")].contains($0.value) })
    }

    @Test func aCommandLineToolCanBeChosenOnWindows() throws {
        let rig = try SettingsRig(#""provider": "anthropic""#)
        rig.service.sessionAvailability = { [.claude: .ready, .codex: .signedOut] }
        for (id, agent) in [("codexSession", SessionAgent.codex), ("claudeSession", .claude)] {
            #expect(rig.set("provider", .string(id)) == nil)
            #expect(try rig.field("provider")?.value == .string(id) && rig.config().ai == .cli(agent))
        }
        #expect(rig.set("provider", .string("kiroSession"))?.code == .badValue)
    }

    @Test func theKeysStateIsTheProvidersNote() throws {
        let rig = try SettingsRig(#""provider": "anthropic""#)
        rig.service.sessionAvailability = { [:] }
        rig.service.keySource = { $0 == .anthropic ? .keychain : .none }
        let notes = Dictionary(uniqueKeysWithValues: rig.choices("provider").map { ($0.value.string ?? "", $0.note) })
        UIText.$scopedLanguage.withValue("en") {
            #expect(notes["anthropic"] == AIStatus.key(.saved(ending: nil)).text && notes["gemini"] == AIStatus.key(.missing).text)
        }
    }

    @Test(arguments: [(SettingsPlatform.windows, ["claude", "custom"]), (.mac, ["claude", "gemini", "kiro", "custom"])])
    func eachPlatformsAgents(platform: SettingsPlatform, agents: [String]) throws {
        let rig = try SettingsRig(platform: platform)
        #expect(rig.offered("agent") == agents)
        for agent in ["gemini", "kiro"] {
            #expect(rig.set("agent", .string(agent))?.code == (agents.contains(agent) ? nil : .badValue), "\(agent)")
        }
    }
}

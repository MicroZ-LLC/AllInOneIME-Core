import Foundation
#if canImport(FoundationNetworking)
import FoundationNetworking
#endif
import Testing
@testable import AllInOneIMECore
import AllInOneIMETestSupport

@Suite(.serialized, FrontContextOn())
struct AutocompleteRepairCredentialsAcceptanceTests {
    static let draft = AutocompleteChatToday.draft
    static let context = Autocomplete.Context(before: draft, messages: AutocompleteChatRig.friday)
    static let onlyTheDraft = "<before>\(draft)</before>"

    static func holdsAMessage(_ text: String) -> Bool {
        ["Friday", "booked at three", "bring the slides", "<conversation>"].contains { text.contains($0) }
    }

    static func user(_ body: String) -> String { AutocompleteChatSend.user(in: body) }

    @Test func r2_withNoChangeTheMessagesGoToBedrockOnceTheCredentialsArrive() async throws {
        try await withInterfaceLanguage("en") {
            let held = try AutocompleteCredentialsRig()
            held.pauseEndsAndCredentialsAreAwaited()
            held.credentials.arrive()
            held.rig.answered()
            #expect(held.stub.allRequests.map { $0.url?.host } == [RepairBedrock.host])
            #expect(held.bodies.allSatisfy(Self.holdsAMessage) && held.credentials.asked == 1)
        }
    }

    static func change(_ held: AutocompleteCredentialsRig, sessionIsTold: Bool, _ change: (inout Config) -> Void) {
        if sessionIsTold { held.rig.es.edit(change) } else { held.rig.es.config.withLock { change(&$0) } }
    }

    @Test(arguments: [true, false])
    func r2a_autocompleteTurnedOffDuringTheWaitSendsNothing(sessionIsTold: Bool) async throws {
        try await withInterfaceLanguage("en") {
            let held = try AutocompleteCredentialsRig()
            held.pauseEndsAndCredentialsAreAwaited()
            Self.change(held, sessionIsTold: sessionIsTold) { $0.autocomplete = false }
            held.credentials.arrive()
            #expect(held.nothingGoes(), "\(held.bodies.map(Self.user))")
            #expect(!held.bodies.contains(where: Self.holdsAMessage) && held.rig.host.ghost == nil)
        }
    }

    enum StillAsks: String, CaseIterable, Sendable { case offButAlwaysOnHere, windowNotRead }

    @Test(arguments: StillAsks.allCases, [true, false])
    func r2a_theRequestGoesWithoutAnyMessage(_ way: StillAsks, sessionIsTold: Bool) async throws {
        try await withInterfaceLanguage("en") {
            let held = try AutocompleteCredentialsRig {
                if way == .offButAlwaysOnHere { $0.appProfiles = [ESRig.chatApp: AppProfile(autocomplete: true)] }
            }
            held.pauseEndsAndCredentialsAreAwaited()
            Self.change(held, sessionIsTold: sessionIsTold) {
                switch way {
                case .offButAlwaysOnHere: $0.autocomplete = false
                case .windowNotRead: $0.agentPageContext = false
                }
            }
            held.credentials.arrive()
            held.rig.answered()
            #expect(held.bodies.map(Self.user) == [Self.onlyTheDraft])
            #expect(!held.bodies.contains(where: Self.holdsAMessage) && held.credentials.asked == 1)
        }
    }

    @Test(arguments: [true, false])
    func r2a_noAIForTheAppDuringTheWaitSendsNothing(sessionIsTold: Bool) async throws {
        try await withInterfaceLanguage("en") {
            let held = try AutocompleteCredentialsRig()
            held.pauseEndsAndCredentialsAreAwaited()
            Self.change(held, sessionIsTold: sessionIsTold) { $0.appProfiles = [ESRig.chatApp: AppProfile(noAI: true)] }
            held.credentials.arrive()
            #expect(held.nothingGoes() && held.model.requests.isEmpty && held.rig.host.ghost == nil)
        }
    }

    @Test(arguments: [Provider.anthropic, .gemini, .openai], [true, false])
    func r2a_anotherServiceInTheCloudGetsItAndBedrockNothing(_ provider: Provider, sessionIsTold: Bool) async throws {
        try await withInterfaceLanguage("en") {
            let held = try AutocompleteCredentialsRig()
            held.pauseEndsAndCredentialsAreAwaited()
            Self.change(held, sessionIsTold: sessionIsTold) { $0.provider = provider }
            held.credentials.arrive()
            held.rig.answered()
            #expect(held.stub.allRequests.map { $0.url?.host } == [RepairBedrock.hosts[provider]])
            #expect(held.stub.requests(host: RepairBedrock.host).isEmpty && held.credentials.asked == 1)
            #expect(held.bodies.allSatisfy(Self.holdsAMessage))
        }
    }

    @Test(arguments: [true, false])
    func r2a_changedToTheCloudWithoutAYesNothingLeavesThisMac(sessionIsTold: Bool) async throws {
        try await withInterfaceLanguage("en") {
            let held = try AutocompleteCredentialsRig()
            held.pauseEndsAndCredentialsAreAwaited()
            Self.change(held, sessionIsTold: sessionIsTold) { $0.provider = .hosted }
            held.credentials.arrive()
            #expect(held.nothingGoes() && held.model.requests.isEmpty && held.rig.host.ghost == nil)
        }
    }

    @Test(arguments: [Provider.apple], [true, false])
    func r2a_withAServiceOnThisMacNothingLeavesItAndNoMessageIsUsed(_ provider: Provider, sessionIsTold: Bool) async throws {
        try await withInterfaceLanguage("en") {
            let held = try AutocompleteCredentialsRig()
            held.pauseEndsAndCredentialsAreAwaited()
            Self.change(held, sessionIsTold: sessionIsTold) { $0.provider = provider }
            held.credentials.arrive()
            held.rig.answered()
            #expect(held.stub.allRequests.isEmpty && held.model.requests.map(\.prompt) == [Self.onlyTheDraft])
        }
    }

    enum Leaving: String, CaseIterable, Sendable { case key, blur, anotherField, escape }

    @Test(arguments: Leaving.allCases)
    func r2b_leavingDuringTheWaitSendsNothing(_ leaving: Leaving) async throws {
        try await withInterfaceLanguage("en") {
            let held = try AutocompleteCredentialsRig()
            held.pauseEndsAndCredentialsAreAwaited()
            switch leaving {
            case .key: held.rig.type("x")
            case .blur: held.rig.host.send(.blur)
            case .anotherField: held.rig.host.focus()
            case .escape: held.rig.host.press(FakeHost.escape)
            }
            held.credentials.arrive()
            #expect(held.nothingGoes() && held.rig.host.ghost == nil && held.credentials.asked == 1)
        }
    }

    static func ask(_ stub: StubHTTP, _ credentials: HeldCredentials, provider: Provider = .bedrock) -> Task<Autocomplete.Answer, any Error> {
        let config = AutocompleteChatSend.config { RepairBedrock.setUp(&$0, provider: provider) }
        let converter = RepairBedrock.converter(stub, credentials) { config }
        return Task { try await converter.autocomplete(context, app: ESRig.chatApp) }
    }

    static func keys(_ stub: StubHTTP) -> [String] { stub.requests(host: RepairBedrock.host).map(RepairBedrock.signedWith) }

    @Test func r2b_aCancelledTaskSendsNothingAfterTheWait() async throws {
        let (stub, credentials) = (RepairBedrock.stub([try RepairBedrock.answer()]), HeldCredentials())
        let task = Self.ask(stub, credentials)
        #expect(await RepairBedrock.until { credentials.isWaiting })
        task.cancel()
        credentials.arrive()
        await #expect(throws: (any Error).self) { try await task.value }
        #expect(stub.allRequests.isEmpty && credentials.asked == 1)
    }

    @Test(arguments: [true, false])
    func r2c_theCredentialsWaitedForAreTheOnesUsed(refreshes: Bool) async throws {
        let (stub, credentials) = (RepairBedrock.stub([try RepairBedrock.answer()]), HeldCredentials(refreshes: refreshes))
        let task = Self.ask(stub, credentials)
        #expect(await RepairBedrock.until { credentials.isWaiting })
        credentials.arrive()
        #expect(try await task.value.messages == 3)
        #expect(credentials.asked == 1 && Self.keys(stub) == [HeldCredentials.key(1)])
    }

    @Test(arguments: [true, false])
    func r2c_expiredCredentialsAreFetchedAnewAndTheRequestGoesOnceMore(refreshes: Bool) async throws {
        let stub = RepairBedrock.stub([RepairBedrock.expired, try RepairBedrock.answer()])
        let credentials = HeldCredentials(refreshes: refreshes)
        let task = Self.ask(stub, credentials)
        #expect(await RepairBedrock.until { credentials.isWaiting })
        credentials.arrive()
        #expect(try await task.value.messages == 3)
        #expect(credentials.asked == 2 && Self.keys(stub) == [HeldCredentials.key(1), HeldCredentials.key(2)])
    }

    @Test(arguments: [true, false])
    func r2c_expiredTwiceEndsThere(refreshes: Bool) async throws {
        let stub = RepairBedrock.stub([RepairBedrock.expired, RepairBedrock.expired, try RepairBedrock.answer()])
        let credentials = HeldCredentials(holding: [], refreshes: refreshes)
        await #expect(throws: (any Error).self) { try await Self.ask(stub, credentials).value }
        #expect(credentials.asked == 2 && Self.keys(stub) == [HeldCredentials.key(1), HeldCredentials.key(2)])
    }

    @Test(arguments: [true, false])
    func r2c_cancelledDuringTheSecondFetchItDoesNotGoAgain(refreshes: Bool) async throws {
        let stub = RepairBedrock.stub([RepairBedrock.expired, try RepairBedrock.answer()])
        let credentials = HeldCredentials(holding: [2], refreshes: refreshes)
        let task = Self.ask(stub, credentials)
        #expect(await RepairBedrock.until { credentials.isWaiting })
        #expect(Self.keys(stub) == [HeldCredentials.key(1)])
        task.cancel()
        credentials.arrive()
        await #expect(throws: (any Error).self) { try await task.value }
        #expect(await !RepairBedrock.until(0.3) { stub.allRequests.count > 1 })
        #expect(credentials.asked == 2)
    }

    @Test(arguments: [Provider.anthropic, .gemini, .openai, .apple, .hosted])
    func r2d_anotherServiceNeverWaitsForAWSCredentials(_ provider: Provider) async throws {
        let (stub, credentials) = (RepairBedrock.stub([try RepairBedrock.answer()]), HeldCredentials())
        let task = Self.ask(stub, credentials, provider: provider)
        let ended = Locked(initialState: false)
        let watch = Task {
            _ = try? await task.value
            ended.withLock { $0 = true }
        }
        #expect(await RepairBedrock.until { ended.withLock { $0 } }, "it waits")
        #expect(credentials.asked == 0)
        #expect(stub.allRequests.map { $0.url?.host } == (RepairBedrock.hosts[provider].map { [$0] } ?? []))
        credentials.arrive()
        await watch.value
    }
}

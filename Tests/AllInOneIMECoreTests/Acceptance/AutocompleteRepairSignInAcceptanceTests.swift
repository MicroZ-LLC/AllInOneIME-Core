import Foundation
import Testing
@testable import AllInOneIMECore
import AllInOneIMETestSupport

@Suite(.serialized, FrontContextOn())
struct AutocompleteRepairSignInAcceptanceTests {
    static let draft = AutocompleteChatToday.draft
    static let context = Autocomplete.Context(before: draft, messages: AutocompleteChatRig.friday)
    static let onlyTheDraft = "<before>\(draft)</before>"

    static func holdsAMessage(_ text: String) -> Bool {
        ["Friday", "booked at three", "bring the slides", "<conversation>"].contains { text.contains($0) }
    }

    static func user(_ body: String) -> String { AutocompleteChatSend.user(in: body) }

    static func change(_ held: AutocompleteSignInRig, sessionIsTold: Bool, _ change: (inout Config) -> Void) {
        if sessionIsTold { held.rig.es.edit(change) } else { held.rig.es.config.withLock { change(&$0) } }
    }

    @Test func r2_withNoChangeTheMessagesGoOnceTheSignInIsRead() async {
        await withInterfaceLanguage("en") {
            let held = AutocompleteSignInRig()
            held.pauseEndsAndTheSignInIsAwaited()
            held.signIn.arrive()
            held.rig.answered()
            #expect(held.hosts == [CloudAutocomplete.host])
            #expect(held.bodies.allSatisfy(Self.holdsAMessage) && held.signIn.otherAIs.isEmpty)
        }
    }

    enum Withdrawn: String, CaseIterable, Sendable {
        case autocompleteOff, yesTakenBack, yesOfAnotherMac, noAIForTheApp

        func change(_ config: inout Config) {
            switch self {
            case .autocompleteOff: config.autocomplete = false
            case .yesTakenBack: config.cloudAutocompleteMac = nil
            case .yesOfAnotherMac: config.cloudAutocompleteMac = CloudAutocomplete.otherMac
            case .noAIForTheApp: config.appProfiles = [ESRig.chatApp: AppProfile(noAI: true)]
            }
        }
    }

    @Test(arguments: Withdrawn.allCases, [true, false])
    func r2a_takenBackDuringTheWaitNothingGoes(_ withdrawn: Withdrawn, sessionIsTold: Bool) async {
        await withInterfaceLanguage("en") {
            let held = AutocompleteSignInRig()
            held.pauseEndsAndTheSignInIsAwaited()
            Self.change(held, sessionIsTold: sessionIsTold, withdrawn.change)
            held.signIn.arrive()
            #expect(held.nothingGoes(), "\(held.bodies.map(Self.user))")
            #expect(held.model.requests.isEmpty && held.rig.host.ghost == nil && held.signIn.otherAIs.isEmpty)
        }
    }

    enum StillAsks: String, CaseIterable, Sendable { case offButAlwaysOnHere, windowNotRead }

    @Test(arguments: StillAsks.allCases, [true, false])
    func r2a_theRequestGoesWithoutAnyMessage(_ way: StillAsks, sessionIsTold: Bool) async {
        await withInterfaceLanguage("en") {
            let held = AutocompleteSignInRig {
                if way == .offButAlwaysOnHere { $0.appProfiles = [ESRig.chatApp: AppProfile(autocomplete: true)] }
            }
            held.pauseEndsAndTheSignInIsAwaited()
            Self.change(held, sessionIsTold: sessionIsTold) {
                switch way {
                case .offButAlwaysOnHere: $0.autocomplete = false
                case .windowNotRead: $0.agentPageContext = false
                }
            }
            held.signIn.arrive()
            held.rig.answered()
            #expect(held.bodies.map(Self.user) == [Self.onlyTheDraft])
        }
    }

    @Test(arguments: Provider.allCases, [true, false])
    func l1_anotherAIForTheCommandsDuringTheWaitChangesNothing(_ provider: Provider, sessionIsTold: Bool) async {
        await withInterfaceLanguage("en") {
            let held = AutocompleteSignInRig()
            held.pauseEndsAndTheSignInIsAwaited()
            Self.change(held, sessionIsTold: sessionIsTold) { $0.provider = provider }
            held.signIn.arrive()
            held.rig.answered()
            #expect(held.hosts == [CloudAutocomplete.host] && held.bodies.allSatisfy(Self.holdsAMessage))
            #expect(held.model.requests.isEmpty && held.signIn.otherAIs.isEmpty, "\(held.signIn.otherAIs)")
        }
    }

    enum Leaving: String, CaseIterable, Sendable { case key, blur, anotherField, escape }

    @Test(arguments: Leaving.allCases)
    func r2b_leavingDuringTheWaitSendsNothing(_ leaving: Leaving) async {
        await withInterfaceLanguage("en") {
            let held = AutocompleteSignInRig()
            held.pauseEndsAndTheSignInIsAwaited()
            switch leaving {
            case .key: held.rig.type("x")
            case .blur: held.rig.host.send(.blur)
            case .anotherField: held.rig.host.focus()
            case .escape: held.rig.host.press(FakeHost.escape)
            }
            held.signIn.arrive()
            #expect(held.nothingGoes() && held.rig.host.ghost == nil)
        }
    }

    @Test func r2b_aCancelledTaskSendsNothingAfterTheWait() async {
        let (stub, signIn, config) = (StubHTTP(), HeldSignIn(), AutocompleteChatSend.config())
        let converter = signIn.converter(stub, model: ContinuingModel()) { config }
        signIn.holdTheNextRead()
        let task = Task { try await converter.autocomplete(Self.context, app: ESRig.chatApp) }
        #expect(await HeldSignIn.until { signIn.isWaiting })
        task.cancel()
        signIn.arrive()
        await #expect(throws: (any Error).self) { try await task.value }
        #expect(stub.allRequests.isEmpty && signIn.otherAIs.isEmpty)
    }
}

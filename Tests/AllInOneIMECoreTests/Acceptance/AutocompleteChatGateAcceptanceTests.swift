import Foundation
import Testing
@testable import AllInOneIMECore
import AllInOneIMETestSupport

@Suite(.serialized, FrontContextOn())
struct AutocompleteChatGateAcceptanceTests {
    static let draft = AutocompleteChatToday.draft
    static let weChat = "com.tencent.xinwechat"

    @Test func p8_whereEveryConditionHoldsTheMessagesGo() async {
        await withInterfaceLanguage("en") {
            let rig = AutocompleteChatRig.readInTime { rig in
                rig.type(Self.draft)
                rig.pauseEndsAndAnswerComes()
            }
            #expect(rig.reader.runs == 1 && rig.requests.count == 1 && rig.user.hasPrefix("<conversation>\n"))
        }
    }

    enum Unmet: String, CaseIterable, Sendable {
        case windowSwitchOff, fieldNotTold, fieldCannotBeTold, mailApp, browser, editor
        case weChat, weChatToldNoPasswordField, clickJustNow, scrollJustNow, alwaysInThisAppOnly, featureOff

        var app: String {
            switch self {
            case .mailApp: "com.apple.mail"
            case .browser: "com.google.Chrome"
            case .editor: ESRig.editor
            case .weChat, .weChatToldNoPasswordField: AutocompleteChatGateAcceptanceTests.weChat
            default: ESRig.chatApp
            }
        }

        var today: String {
            switch self {
            case .mailApp: AutocompleteChatRecorded.mail
            case .browser, .editor: AutocompleteChatRecorded.other
            default: AutocompleteChatRecorded.chat
            }
        }
    }

    static func meetAllBut(_ unmet: Unmet, _ rig: AutocompleteChatRig) {
        switch unmet {
        case .windowSwitchOff: rig.es.edit { $0.agentPageContext = false }
        case .fieldNotTold: rig.host.fieldReadsWait = true
        case .fieldCannotBeTold, .weChat: rig.host.cannotTellPasswordField = true
        case .alwaysInThisAppOnly:
            rig.es.edit {
                $0.autocomplete = false
                $0.appProfiles = [unmet.app: AppProfile(autocomplete: true)]
            }
        default: break
        }
    }

    @Test(arguments: Unmet.allCases)
    func p8_withOneConditionUnmetNothingIsReadAndTodaysRequestGoes(_ unmet: Unmet) async {
        await withInterfaceLanguage("en") {
            Features.$frontContextInTests.withValue(unmet != .featureOff) {
                let rig = AutocompleteChatRig(app: unmet.app)
                Self.meetAllBut(unmet, rig)
                rig.host.focus()
                rig.type(String(Self.draft.dropLast()))
                switch unmet {
                case .clickJustNow: rig.used.use(.click)
                case .scrollJustNow: rig.used.use(.scroll)
                default: break
                }
                rig.es.clock.advance(0.3)
                rig.type(String(Self.draft.suffix(1)))
                rig.host.fieldReadsWait = false
                rig.pauseEndsAndAnswerComes()
                #expect(rig.reader.runs == 0, "nothing is read")
                #expect(rig.requests == [unmet.today])
                #expect(rig.host.ghost == " tomorrow at noon.", "suggestions come as today")
            }
        }
    }

    @Test(arguments: [UsedInputs.Kind.click, .scroll], [(0.9, 0), (1.1, 1)])
    func p8_aSecondAfterAClickOrAScrollItReadsAgain(_ kind: UsedInputs.Kind, _ ago: (seconds: TimeInterval, reads: Int)) async {
        await withInterfaceLanguage("en") {
            let rig = AutocompleteChatRig()
            rig.type(String(Self.draft.dropLast()))
            rig.used.use(kind)
            rig.es.clock.advance(ago.seconds - AutocompleteChatRig.pause)
            rig.type(String(Self.draft.suffix(1)))
            rig.pauseEndsAndAnswerComes()
            #expect(rig.reader.runs == ago.reads && rig.requests.count == 1)
            #expect((rig.requests == [AutocompleteChatRecorded.chat]) == (ago.reads == 0))
        }
    }

    enum Silent: String, CaseIterable, Sendable {
        case terminal, passwordManager, noAIApp, secureInput, passwordField, selectedText, pinyin, translateAsYouType, switchOff
    }

    static func silence(_ silent: Silent, _ rig: AutocompleteChatRig) {
        switch silent {
        case .terminal:
            rig.host.terminal = true
            rig.host.focus()
        case .passwordManager:
            rig.host.app = ESRig.passwordManager
            rig.reader.apps.withLock { $0.insert(ESRig.passwordManager) }
            rig.host.focus()
        case .noAIApp: rig.es.edit { $0.appProfiles = [ESRig.chatApp: AppProfile(noAI: true)] }
        case .passwordField:
            rig.host.passwordField = true
            rig.host.focus()
        case .translateAsYouType: _ = rig.host.session.apply(rig.host.composer.setTranslateMode(TranslateMode.Session(target: .chinese)))
        case .switchOff: rig.es.edit { $0.autocomplete = false }
        case .secureInput, .selectedText, .pinyin: break
        }
    }

    @Test(arguments: Silent.allCases, [true, false])
    func p8_whereAutocompleteNeverRunsNothingIsReadAndNothingGoes(_ silent: Silent, beforeTyping: Bool) async {
        await withInterfaceLanguage("en") {
            let rig = AutocompleteChatRig()
            if beforeTyping {
                Self.silence(silent, rig)
                if silent == .secureInput { rig.es.secureInput.withLock { $0 = true } }
            }
            rig.type(Self.draft)
            if !beforeTyping { Self.silence(silent, rig) }
            switch silent {
            case .secureInput: rig.es.secureInput.withLock { $0 = true }
            case .selectedText: rig.host.selection = 0..<6
            case .pinyin:
                rig.host.composer.setInputMode(.chinese)
                rig.type("ni")
                #expect(rig.host.composer.isComposing)
            default: break
            }
            rig.pauseEnds()
            #expect(rig.nothingGoes() && rig.reader.runs == 0 && rig.host.ghost == nil)
        }
    }

    @Test func p8_secureInputThatStartsRightBeforeTheReadStopsIt() async {
        await withInterfaceLanguage("en") {
            let rig = AutocompleteChatRig()
            let host = rig.host
            host.session.services.secureInputActive = { [unowned host] in host.session.autocomplete.asked != nil }
            rig.type(Self.draft)
            rig.pauseEndsAndAnswerComes()
            #expect(rig.reader.runs == 0 && !rig.requests.contains { $0.contains("booked at three") })
        }
    }

    enum Local: String, CaseIterable, Sendable { case apple, hosted }

    @Test(arguments: Local.allCases)
    func p8_withAppleIntelligenceOrTheCloudNothingIsReadAndNothingGoesToTheNetwork(_ local: Local) async {
        await withInterfaceLanguage("en") {
            let rig = AutocompleteChatRig { $0.provider = local == .apple ? .apple : .hosted }
            let model = ContinuingModel { _ in " tomorrow at noon." }
            let config = rig.es.config
            rig.host.session.services.converter = Converter(
                client: BedrockClient(session: rig.es.stub.session()), loadConfig: { config.withLock { $0 } },
                loadCredentials: { _ in throw ProviderError.missingKey(.bedrock) }, loadKey: { _, _ in ESRig.providerKey },
                loadJargon: { _ in [] }, appleModel: model, hasAWSProfile: { _ in false })
            rig.type(Self.draft)
            rig.pauseEndsAndAnswerComes()
            #expect(rig.reader.runs == 0 && rig.es.stub.allRequests.isEmpty)
            #expect(model.requests.map(\.prompt) == ["<before>\(Self.draft)</before>"])
            #expect(rig.host.ghost == " tomorrow at noon.")
        }
    }

    @Test func r3_withACLIPickedTheFasterProviderGetsTheMessages() async {
        await withInterfaceLanguage("en") {
            let rig = AutocompleteChatRig { $0.questionBackend = .claudeSession }
            #expect(rig.host.settle(timeout: 5) { rig.host.session.autocomplete.fastRoute == .some(.cloud(.anthropic)) })
            rig.type(Self.draft)
            rig.pauseEndsAndAnswerComes()
            #expect(rig.reader.runs == 1 && rig.requests.count == 1 && rig.user.hasPrefix("<conversation>\n"))
        }
    }

    @Test func p1_aNewInstallHasItOffAndNothingIsReadOrSent() async {
        #expect(!Config.default.autocomplete)
        await withInterfaceLanguage("en") {
            let rig = AutocompleteChatRig { $0.autocomplete = Config.default.autocomplete }
            rig.type(Self.draft)
            rig.pauseEnds()
            #expect(rig.nothingGoes() && rig.reader.runs == 0)
        }
    }

    enum Switch: String, CaseIterable, Sendable { case window, autocomplete }

    static func turnOff(_ which: Switch, in config: inout Config) {
        switch which {
        case .window: config.agentPageContext = false
        case .autocomplete: config.autocomplete = false
        }
    }

    @Test(arguments: Switch.allCases, [true, false])
    func p9_aSwitchTurnedOffDuringTheReadSendsNoMessage(_ which: Switch, sessionIsTold: Bool) async {
        await withInterfaceLanguage("en") {
            let rig = AutocompleteChatRig { $0.appProfiles = [ESRig.chatApp: AppProfile(autocomplete: true)] }
            rig.reader.holds(AutocompleteChatRig.friday)
            rig.type(Self.draft)
            rig.pauseEnds()
            #expect(rig.readerRuns())
            if sessionIsTold {
                rig.es.edit { Self.turnOff(which, in: &$0) }
            } else {
                rig.es.config.withLock { Self.turnOff(which, in: &$0) }
            }
            rig.readerEnds()
            rig.answered()
            #expect(rig.requests == [AutocompleteChatRecorded.chat])
        }
    }

    @Test(arguments: Switch.allCases)
    func p9_theConverterSendsNoMessageOnceASwitchIsOff(_ which: Switch) async {
        let context = Autocomplete.Context(before: Self.draft, messages: AutocompleteChatRig.friday)
        let on = await AutocompleteChatSend.send(context)
        #expect(on.conversation.count == 3 && on.answer?.messages == 3)
        let off = await AutocompleteChatSend.send(context, config: AutocompleteChatSend.config { Self.turnOff(which, in: &$0) })
        #expect(AutocompleteChatToday.normal(off.body) == AutocompleteChatRecorded.chat && off.answer?.messages == 0)
        let apple = await AutocompleteChatSend.send(context, config: AutocompleteChatSend.config { $0.provider = .apple })
        #expect(apple.requests.isEmpty && apple.onDevice.map(\.prompt) == ["<before>\(Self.draft)</before>"])
    }

    @Test func p24_theLineInPrivacyStandsOnlyWhileMessagesCanGo() {
        let ways: [(Provider, Bool)] = [(.anthropic, true), (.gemini, true), (.openai, true), (.bedrock, true), (.apple, false), (.hosted, false)]
        for (provider, sends) in ways {
            #expect(Autocomplete.sendsMessages(AutocompleteChatSend.config { $0.provider = provider }) == sends, "\(provider)")
            #expect(!Autocomplete.sendsMessages(AutocompleteChatSend.config { ($0.provider, $0.agentPageContext) = (provider, false) }))
        }
        Features.$frontContextInTests.withValue(false) { #expect(!Autocomplete.sendsMessages(AutocompleteChatSend.config())) }
    }
}

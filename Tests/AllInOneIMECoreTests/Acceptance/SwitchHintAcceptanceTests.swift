import Foundation
import Testing
@testable import AllInOneIMECore
import AllInOneIMETestSupport

private let weChatApp = "com.tencent.xinWeChat"
private let agreedWords = "已切到英文。这个 App 会自动用中文，不用先按 Shift。"

private final class AgreedMac {
    let folder = FileManager.default.temporaryDirectory
        .appendingPathComponent("switch-hint-acceptance-\(UUID().uuidString)", isDirectory: true)
    var learned: LearnedStore
    var config = Config.default

    var file: URL { folder.appendingPathComponent("learned.json") }

    init(_ order: [Language] = [.english, .chinese]) {
        config.setOrder(order)
        learned = AgreedMac.store(folder.appendingPathComponent("learned.json"))
    }

    deinit { try? FileManager.default.removeItem(at: folder) }

    static func store(_ file: URL) -> LearnedStore {
        LearnedStore(file: file, autocomplete: AutocompleteStore(), temperature: TemperatureSupport(file: nil))
    }

    func restart() {
        learned.flush()
        learned = AgreedMac.store(file)
    }

    func field(in app: String = weChatApp) -> FakeHost {
        let config = config
        let engine = FakeEngine()
        var services = SessionServices(loadSettings: { config })
        services.levelOne = { .engine(engine) }
        services.learned = learned
        services.pointerUsedWithin = { _ in false }
        services.weekStats = WeekStats(salt: Data(repeating: 7, count: 32))
        let host = FakeHost(services: services)
        host.app = app
        host.appTypesKeys = true
        host.focus()
        return host
    }

    func seesHint(in app: String = weChatApp) -> Bool {
        let host = field(in: app)
        host.shiftByHabit()
        host.halfASecondLater()
        return host.toldNotNeeded
    }
}

private extension FakeHost {
    func shiftByHabit() {
        modifiers(ModifierChange(key: .modifier(.shift, .left), modifiers: [.shift, .leftShift], timestamp: 100))
        modifiers(ModifierChange(key: .modifier(.shift, .left), modifiers: [], timestamp: 100.1))
    }

    var delaysOfWaitingHints: [TimeInterval] {
        timers.filter(Self.isHint).compactMap { timerDelays[$0] }
    }

    var newestNoticeTimer: TimerID? { timers.last(where: Self.isNotice) }

    func halfASecondLater() { fireTimers(where: Self.isHint) }

    var toldNotNeeded: Bool { [noticeAlone, panel?.detail].contains { $0?.contains("不用先按") == true } }

    static func isHint(_ timer: TimerID) -> Bool { if case .switchHint = timer { true } else { false } }

    static func isNotice(_ timer: TimerID) -> Bool { if case .notice = timer { true } else { false } }
}

@Suite(.serialized)
struct SwitchHintAcceptanceTests {
    private func inChinese(_ order: [Language] = [.english, .chinese], _ body: (AgreedMac) throws -> Void) async rethrows {
        try await withInterfaceLanguage("zh") { try body(AgreedMac(order)) }
    }

    @Test func theSwitchHappensAtOnceAndTheAgreedLineComesHalfASecondLater() async {
        await inChinese { mac in
            let host = mac.field()
            #expect(host.composer.inputLanguage == .chinese)
            host.shiftByHabit()
            #expect(host.composer.inputLanguage == .english)
            #expect(!host.toldNotNeeded)
            #expect(host.delaysOfWaitingHints == [0.5])
            host.halfASecondLater()
            #expect(host.noticeAlone == agreedWords)
            #expect(host.composer.inputLanguage == .english)
            #expect(host.document.isEmpty)
        }
    }

    @Test func theLineStaysAboutFourSecondsAndGoesByItself() async throws {
        try await inChinese { mac in
            let host = mac.field()
            host.shiftByHabit()
            let ofTheSwitch = try #require(host.newestNoticeTimer)
            host.halfASecondLater()
            let ofTheHint = try #require(host.newestNoticeTimer)
            #expect(ofTheHint != ofTheSwitch)
            #expect(host.timerDelays[ofTheHint] == 3.8)
            host.fireTimers { $0 == ofTheSwitch }
            #expect(host.toldNotNeeded, "the switch's own shorter notice doesn't take it down")
            host.fireTimers { $0 == ofTheHint }
            #expect(!host.toldNotNeeded)
            #expect(host.composer.inputLanguage == .english)
        }
    }

    @Test func aSecondTapGoesBackToChineseAndTellsNothing() async {
        await inChinese { mac in
            let host = mac.field()
            host.shiftByHabit()
            host.halfASecondLater()
            host.shiftByHabit()
            #expect(host.composer.inputLanguage == .chinese)
            #expect(!host.toldNotNeeded)
            host.halfASecondLater()
            #expect(!host.toldNotNeeded)
            host.shiftByHabit()
            host.halfASecondLater()
            #expect(host.composer.inputLanguage == .english)
            #expect(!host.toldNotNeeded, "told once in a field")
        }
    }

    @Test func threeTimesInAnAppWithRestartsBetween() async {
        await inChinese { mac in
            var seen: [Bool] = []
            for _ in 1...5 {
                seen.append(mac.seesHint())
                mac.restart()
            }
            #expect(seen == [true, true, true, false, false])
        }
    }

    @Test func eachAppHasItsOwnCount() async {
        await inChinese { mac in
            let other = "com.example.chat"
            for _ in 1...2 { mac.learned.corrected(other, to: .language(.chinese)) }
            for _ in 1...3 { #expect(mac.seesHint()) }
            #expect(!mac.seesHint())
            for _ in 1...3 { #expect(mac.seesHint(in: other)) }
            #expect(!mac.seesHint(in: other))
        }
    }

    @Test func theAppIDsCaseMakesNoOtherApp() async {
        await inChinese { mac in
            let spellings = [weChatApp, weChatApp.lowercased(), weChatApp.uppercased(), weChatApp]
            #expect(spellings.map { mac.seesHint(in: $0) } == [true, true, true, false])
        }
    }

    @Test(arguments: [#"{"switchHints":"often"}"#, #"{"switchHints":{"com.tencent.xinwechat":"x"}}"#, "{}"])
    func aFileWithoutAUsableCountStillWorks(_ contents: String) async throws {
        try await inChinese { mac in
            try FileManager.default.createDirectory(at: mac.folder, withIntermediateDirectories: true)
            try Data(contents.utf8).write(to: mac.file)
            mac.learned = AgreedMac.store(mac.file)
            #expect((1...4).map { _ in mac.seesHint() } == [true, true, true, false])
        }
    }

    @Test func forgetAllStartsTheCountAgain() async {
        await inChinese { mac in
            for _ in 1...3 { _ = mac.seesHint() }
            #expect(!mac.seesHint())
            mac.learned.forgetAll()
            #expect(mac.seesHint())
        }
    }

    @Test func leavingTheFieldFirstTellsNothingInTheNextOneAndCountsNothing() async {
        await inChinese { mac in
            for _ in 1...4 {
                let host = mac.field()
                host.shiftByHabit()
                host.send(.blur)
                host.app = "com.example.editor"
                host.focus()
                host.halfASecondLater()
                #expect(!host.toldNotNeeded)
            }
            #expect(mac.seesHint())
        }
    }

    @Test func comingBackToTheAppInTimeDoesNotBringTheOldLine() async {
        await inChinese { mac in
            let host = mac.field()
            host.shiftByHabit()
            host.send(.blur)
            host.focus()
            host.halfASecondLater()
            #expect(!host.toldNotNeeded)
        }
    }

    @Test func comingBackFromAnotherAppStartsInChineseAndTellsAgain() async {
        await inChinese { mac in
            let host = mac.field()
            host.shiftByHabit()
            host.halfASecondLater()
            #expect(host.toldNotNeeded)
            host.send(.blur)
            host.app = "com.example.editor"
            host.focus()
            #expect(host.composer.inputLanguage == .english)
            host.send(.blur)
            host.app = weChatApp
            host.focus()
            #expect(host.composer.inputLanguage == .chinese)
            host.shiftByHabit()
            host.halfASecondLater()
            #expect(host.toldNotNeeded)
        }
    }

    @Test func aPasswordFieldIsToldNothing() async {
        await inChinese { mac in
            for _ in 1...4 {
                let told = mac.field()
                told.shiftByHabit()
                told.send(.passwordField(true, focus: told.session.fieldSession))
                told.halfASecondLater()
                #expect(!told.toldNotNeeded)
                let secure = mac.field()
                secure.secure = true
                secure.shiftByHabit()
                secure.halfASecondLater()
                #expect(!secure.toldNotNeeded)
            }
            #expect(mac.seesHint(), "none of them counted")
        }
    }

    @Test func pinyinBeingTypedIsNoHabitTap() async {
        await inChinese { mac in
            let host = mac.field()
            host.type("ni")
            #expect(host.composer.isComposing)
            host.shiftByHabit()
            #expect(host.composer.inputLanguage == .english)
            host.halfASecondLater()
            #expect(!host.toldNotNeeded)
        }
    }

    @Test func pinyinStartedBeforeTheLineIsDueIsLeftAlone() async {
        await inChinese { mac in
            let host = mac.field()
            host.shiftByHabit()
            host.shiftByHabit()
            host.type("ni")
            host.halfASecondLater()
            #expect(host.composer.isComposing)
            #expect(!host.toldNotNeeded)
        }
    }

    @Test func aPanelOpenedBeforeTheLineIsDueIsLeftAloneAndNothingCounted() async {
        await inChinese { mac in
            for _ in 1...4 {
                let host = mac.field()
                host.clipboardHistory = [ClipboardHistoryItem(text: "copied before", copiedAt: Date())]
                host.keepClipboardHistory()
                host.shiftByHabit()
                host.press(FakeHost.controlV)
                #expect(host.panel != nil)
                host.halfASecondLater()
                #expect(host.panel != nil)
                #expect(!host.toldNotNeeded)
            }
            #expect(mac.seesHint())
        }
    }

    @Test func aCommandListOpenedBeforeTheLineIsDueIsLeftAlone() async {
        await inChinese { mac in
            let host = mac.field()
            host.shiftByHabit()
            host.type("@")
            #expect(host.panel != nil)
            host.halfASecondLater()
            #expect(!host.toldNotNeeded)
        }
    }

    @Test func capsLockAsTheSwitchKeyIsNamedAndShiftThenDoesNothing() async {
        await inChinese { mac in
            mac.config.switchKey = .capsLock
            let shift = mac.field()
            shift.shiftByHabit()
            #expect(shift.composer.inputLanguage == .chinese)
            #expect(shift.delaysOfWaitingHints.isEmpty)
            let caps = mac.field()
            caps.modifiers(ModifierChange(key: .capsLock, modifiers: [.capsLock], timestamp: 100))
            #expect(caps.composer.inputLanguage == .english)
            caps.halfASecondLater()
            #expect(caps.noticeAlone == "已切到英文。这个 App 会自动用中文，不用先按大写锁定键。")
        }
    }

    @Test func withThreeInputsTheLineNamesTheOneSwitchedTo() async {
        await inChinese([.english, .chinese, .french]) { mac in
            let host = mac.field()
            #expect(host.composer.inputLanguages == [.english, .chinese, .french])
            #expect(host.composer.inputLanguage == .chinese)
            host.shiftByHabit()
            #expect(host.composer.inputLanguage == .french)
            host.halfASecondLater()
            #expect(host.noticeAlone == "已切到法语。这个 App 会自动用中文，不用先按 Shift。")
            host.shiftByHabit()
            #expect(host.composer.inputLanguage == .english, "the round goes on")
            host.halfASecondLater()
            #expect(!host.toldNotNeeded)
            host.shiftByHabit()
            #expect(host.composer.inputLanguage == .chinese)
        }
    }

    @Test func aLanguageChosenFromTheConversationIsNotTheAppsStart() async {
        await inChinese { mac in
            let app = "com.example.chat"
            for _ in 1...2 { mac.learned.corrected(app, to: .language(.chinese)) }
            let host = mac.field(in: app)
            #expect(host.composer.inputLanguage == .chinese)
            let focus = host.session.fieldSession
            host.send(.passwordField(false, focus: focus))
            host.send(.conversation(
                ConversationRead(title: "team", before: "Thanks, see you at the standup tomorrow", titleIsSpecific: true), focus: focus))
            #expect(host.composer.inputLanguage == .english)
            host.shiftByHabit()
            #expect(host.composer.inputLanguage == .chinese)
            host.halfASecondLater()
            #expect(!host.toldNotNeeded)
        }
    }

    @Test func aChineseConversationInAnAppThatStartsInEnglishTellsNothing() async {
        await inChinese { mac in
            let host = mac.field(in: "com.example.editor")
            let focus = host.session.fieldSession
            host.send(.passwordField(false, focus: focus))
            host.send(.conversation(
                ConversationRead(title: "team", before: "我们明天上午开会讨论", titleIsSpecific: true), focus: focus))
            #expect(host.composer.inputLanguage == .chinese)
            host.shiftByHabit()
            #expect(host.composer.inputLanguage == .english)
            host.halfASecondLater()
            #expect(!host.toldNotNeeded)
        }
    }

    @Test func aConversationReadAfterTheTapKeepsTheSwitchAndTheLine() async {
        await inChinese { mac in
            let app = "com.example.chat"
            for _ in 1...2 { mac.learned.corrected(app, to: .language(.chinese)) }
            let host = mac.field(in: app)
            #expect(host.composer.inputLanguage == .chinese)
            let focus = host.session.fieldSession
            host.send(.passwordField(false, focus: focus))
            host.shiftByHabit()
            host.send(.conversation(
                ConversationRead(title: "team", before: "我们明天上午开会讨论", titleIsSpecific: true), focus: focus))
            #expect(host.composer.inputLanguage == .english)
            host.halfASecondLater()
            #expect(host.noticeAlone == agreedWords)
        }
    }

    @Test func anAppLearnedToStartInChineseTellsIt() async {
        await inChinese { mac in
            let app = "com.example.editor"
            for _ in 1...2 {
                let host = mac.field(in: app)
                #expect(host.composer.inputLanguage == .english)
                host.shiftByHabit()
                host.halfASecondLater()
                #expect(!host.toldNotNeeded)
                host.type("ni ")
            }
            let host = mac.field(in: app)
            #expect(host.composer.inputLanguage == .chinese)
            host.shiftByHabit()
            host.halfASecondLater()
            #expect(host.noticeAlone == agreedWords)
        }
    }

    @Test(arguments: [false, true]) func twoCorrectedFieldsInARowStillChangeTheStart(_ lineSeen: Bool) async {
        await inChinese { mac in
            for round in 1...2 {
                let host = mac.field()
                #expect(host.composer.inputLanguage == .chinese)
                host.shiftByHabit()
                if lineSeen { host.halfASecondLater() }
                #expect(host.toldNotNeeded == lineSeen)
                #expect(mac.learned.startingInput(in: weChatApp) == nil, "a tap alone teaches nothing")
                host.type("o")
                #expect(!host.toldNotNeeded)
                #expect((mac.learned.startingInput(in: weChatApp) == .language(.english)) == (round == 2))
            }
            let next = mac.field()
            #expect(next.composer.inputLanguage == .english)
            next.shiftByHabit()
            next.halfASecondLater()
            #expect(!next.toldNotNeeded)
        }
    }

    @Test func tapsWithoutTypingAndTapsTakenBackTeachNothing() async {
        await inChinese { mac in
            for _ in 1...3 {
                #expect(mac.seesHint())
                let host = mac.field()
                host.shiftByHabit()
                host.shiftByHabit()
                host.type("ni ")
            }
            #expect(mac.learned.startingInput(in: weChatApp) == nil)
            #expect(mac.field().composer.inputLanguage == .chinese)
        }
    }

    @Test func theEnglishLineSaysTheSameAndHasTimeToBeRead() async throws {
        try await withInterfaceLanguage("en") {
            let host = AgreedMac().field()
            host.shiftByHabit()
            host.halfASecondLater()
            #expect(host.noticeAlone == "Switched to English. This app starts in Chinese by itself, no need to press Shift first.")
            let timer = try #require(host.newestNoticeTimer)
            #expect(host.timerDelays[timer] == 5)
        }
    }
}

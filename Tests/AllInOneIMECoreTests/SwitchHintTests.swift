import Foundation
import Testing
@testable import AllInOneIMECore
import AllInOneIMETestSupport

private let weChat = "com.tencent.xinWeChat"

private final class HintWorld {
    let folder = FileManager.default.temporaryDirectory.appendingPathComponent("switch-hint-\(UUID().uuidString)", isDirectory: true)
    var learned: LearnedStore
    var config = Config.default

    init(first: Language = .english, second: Language = .chinese) {
        config.setOrder([first, second])
        learned = LearnedStore(file: folder.appendingPathComponent("learned.json"), autocomplete: AutocompleteStore(),
                               temperature: TemperatureSupport(file: nil))
    }

    deinit { try? FileManager.default.removeItem(at: folder) }

    func relaunch() {
        learned.flush()
        learned = LearnedStore(file: learned.file, autocomplete: learned.autocomplete, temperature: learned.temperature)
    }

    func field(_ app: String = weChat) -> FakeHost {
        let config = config
        var services = SessionServices(loadSettings: { config })
        let engine = FakeEngine()
        services.levelOne = { .engine(engine) }
        services.learned = learned
        services.pointerUsedWithin = { _ in false }
        let host = FakeHost(services: services)
        host.app = app
        host.appTypesKeys = true
        host.focus()
        return host
    }
}

private extension FakeHost {
    func tapShift() {
        modifiers(ModifierChange(key: .modifier(.shift, .left), modifiers: [.shift, .leftShift], timestamp: 100))
        modifiers(ModifierChange(key: .modifier(.shift, .left), modifiers: [], timestamp: 100.1))
    }

    var hintsPending: Int { timers.filter(Self.isHint).count }

    func hintDue() { fireTimers(where: Self.isHint) }

    static func isHint(_ timer: TimerID) -> Bool { if case .switchHint = timer { true } else { false } }

    var hint: String? { noticeAlone.flatMap { $0.contains("This app starts in") ? $0 : nil } }

    var learnedStart: String? { noticeAlone.flatMap { $0.contains("starts in English from now on") ? $0 : nil } }
}

@Suite(.serialized)
struct SwitchHintTests {
    private func inEnglish(_ body: (HintWorld) throws -> Void) async rethrows {
        try await withInterfaceLanguage("en") { try body(HintWorld()) }
    }

    @Test func switchingAwayFromTheInputAnAppStartsInTellsItIsNotNeeded() async {
        await inEnglish { world in
            let host = world.field()
            #expect(host.composer.inputLanguage == .chinese)
            host.tapShift()
            #expect(host.composer.inputLanguage == .english && host.noticeAlone == "English")
            host.hintDue()
            #expect(host.noticeAlone == "Switched to English. This app starts in Chinese by itself, no need to press Shift first.")
            #expect(host.composer.inputLanguage == .english, "the switch stays")
            host.tapShift()
            #expect(host.composer.inputLanguage == .chinese && host.noticeAlone == "Chinese")
            #expect(host.hintsPending == 0, "going back is no needless switch")
        }
    }

    @Test func itIsToldInChinese() async {
        await withInterfaceLanguage("zh") {
            let host = HintWorld().field()
            host.tapShift()
            host.hintDue()
            #expect(host.noticeAlone == "已切到英文。这个 App 会自动用中文，不用先按 Shift。")
        }
    }

    @Test func anAppTellsItThreeTimesInAllAlsoAcrossARestart() async {
        await inEnglish { world in
            for round in 1...4 {
                let host = world.field()
                host.tapShift()
                host.hintDue()
                #expect((host.hint != nil) == (round <= 3), "round \(round)")
                world.relaunch()
            }
        }
    }

    @Test func twoHintsDueAtOnceStayWithinTheThree() async {
        await inEnglish { world in
            for _ in 1...2 { #expect(world.learned.takeSwitchHint(in: weChat)) }
            let hosts = [world.field(), world.field()]
            for host in hosts { host.tapShift() }
            for host in hosts { host.hintDue() }
            #expect(hosts.map { $0.hint != nil } == [true, false])
            #expect(!world.learned.takeSwitchHint(in: weChat))
        }
    }

    @Test(arguments: [true, false]) func anAppThatLearnsAnotherStartSaysSoUnlessTheHintJustSaidTheOpposite(_ hinted: Bool) async {
        await inEnglish { world in
            for round in 1...2 {
                let host = world.field()
                host.tapShift()
                if hinted { host.hintDue() }
                #expect((host.hint != nil) == hinted)
                host.type("h")
                #expect((host.learnedStart != nil) == (round == 2 && !hinted), "round \(round): \(host.noticeAlone ?? "nothing")")
                host.type("i")
                #expect(host.learnedStart == nil, "typing on takes it down")
            }
            #expect(world.learned.startingInput(in: weChat) == .language(.english))
        }
    }

    @Test func aHintOfAnEarlierSwitchDoesNotKeepTheLearnedStartQuiet() async {
        await inEnglish { world in
            for round in 1...2 {
                let host = world.field()
                host.tapShift()
                host.hintDue()
                #expect(host.hint != nil)
                host.tapShift()
                host.tapShift()
                host.type("h")
                #expect((host.learnedStart != nil) == (round == 2), "round \(round): \(host.noticeAlone ?? "nothing")")
            }
        }
    }

    @Test func theCountAloneIsKeptUntilForgetAll() async {
        await inEnglish { world in
            #expect(!world.learned.keepsAnything)
            #expect(world.learned.takeSwitchHint(in: weChat))
            #expect(world.learned.keepsAnything && world.learned.items { _ in nil }.isEmpty)
            world.learned.forgetAll()
            #expect(!world.learned.keepsAnything)
        }
    }

    @Test func aHintNotSeenIsNotCounted() async {
        await inEnglish { world in
            for _ in 1...4 {
                let host = world.field()
                host.tapShift()
                host.type("o")
                host.hintDue()
                #expect(host.hint == nil, "typing went on")
                world.learned.forget(LearnedItem(kind: .startingInput(app: weChat, input: .language(.english))))
            }
            let host = world.field()
            host.tapShift()
            host.hintDue()
            #expect(host.hint != nil)
        }
    }

    @Test func typingTakesTheHintDown() async {
        await inEnglish { world in
            let host = world.field()
            host.tapShift()
            host.hintDue()
            #expect(host.hint != nil)
            host.type("o")
            #expect(host.hint == nil)
        }
    }

    @Test func openingClipboardHistoryTakesTheHintDown() async {
        await inEnglish { world in
            let host = world.field()
            host.clipboardHistory = [ClipboardHistoryItem(text: "copied before", copiedAt: Date())]
            host.keepClipboardHistory()
            host.tapShift()
            host.hintDue()
            #expect(host.hint != nil)
            host.press(FakeHost.controlV)
            #expect(host.panel?.rows.isEmpty == false)
            #expect(host.session.notice == nil && host.panel?.detail?.contains("This app starts in") != true)
        }
    }

    @Test func aSwitchBackOrLeavingTheFieldBeforeItIsDueSaysNothing() async {
        await inEnglish { world in
            let back = world.field()
            back.tapShift()
            back.tapShift()
            back.hintDue()
            #expect(back.hint == nil)
            let left = world.field()
            left.tapShift()
            left.send(.blur)
            left.hintDue()
            #expect(left.hint == nil)
        }
    }

    @Test func aSwitchAfterTypingSaysNothing() async {
        await inEnglish { world in
            let host = world.field()
            host.type("ni ")
            host.tapShift()
            #expect(host.hintsPending == 0)
        }
    }

    @Test func anAppThatStartsLikeEveryOtherSaysNothing() async {
        await inEnglish { world in
            let host = world.field("com.example.editor")
            host.tapShift()
            #expect(host.composer.inputLanguage == .chinese && host.hintsPending == 0)
        }
        await withInterfaceLanguage("en") {
            let host = HintWorld(first: .chinese, second: .english).field()
            host.tapShift()
            #expect(host.composer.inputLanguage == .english && host.hintsPending == 0, "Chinese is where every app starts")
        }
    }

    @Test func aLearnedStartTellsItToo() async {
        await inEnglish { world in
            let app = "com.example.editor"
            for _ in 1...2 { world.learned.corrected(app, to: .language(.chinese)) }
            let host = world.field(app)
            #expect(host.composer.inputLanguage == .chinese)
            host.tapShift()
            host.hintDue()
            #expect(host.hint?.contains("Chinese") == true)
        }
    }

    @Test func translateAsYouTypeShowsItsOwnLineInstead() async {
        await inEnglish { world in
            let host = world.field()
            _ = host.session.apply(host.composer.setTranslateMode(TranslateMode.Session(target: .english)))
            host.tapShift()
            #expect(host.composer.inputLanguage == .english && host.hintsPending == 0)
        }
    }

    @Test func capsLockIsNamedWhereItSwitches() async {
        await inEnglish { world in
            world.config.switchKey = .capsLock
            let host = world.field()
            host.modifiers(ModifierChange(key: .capsLock, modifiers: [.capsLock], timestamp: 100))
            host.hintDue()
            #expect(host.hint?.contains("press Caps Lock first") == true, "\(host.noticeAlone ?? "nothing")")
        }
    }
}

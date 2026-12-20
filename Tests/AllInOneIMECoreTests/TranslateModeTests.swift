import Foundation
import Testing
@testable import AllInOneIMECore

final class HandClock: @unchecked Sendable {
    var now: TimeInterval = 100
    var pointer = CGPoint(x: 500, y: 300)
    var stickyKeys = false
}

final class HoldProbe {
    let clock = HandClock()
    lazy var hold = TranslateMode.ShiftHold(now: { [clock] in clock.now }, pointer: { [clock] in clock.pointer },
                                            stickyKeys: { [clock] in clock.stickyKeys })

    func flags(_ keyCode: UInt16 = VirtualKey.leftShift, _ modifiers: KeyModifiers) -> Bool {
        hold.flagsChanged(keyCode: keyCode, modifiers: modifiers)
    }
    func down(_ keyCode: UInt16 = VirtualKey.leftShift) -> Bool { flags(keyCode, .shift) }
    func up(_ keyCode: UInt16 = VirtualKey.leftShift) -> Bool { flags(keyCode, []) }
    func key() { hold.keyDown() }
    func wait(_ seconds: TimeInterval) { clock.now += seconds }
    func move(_ dx: CGFloat, _ dy: CGFloat = 0) { clock.pointer.x += dx; clock.pointer.y += dy }
    func poll(pointerUsed: Bool = false) -> TranslateMode.ShiftHold.Due? { hold.poll(pointerUsed: pointerUsed) }
}

struct ShiftHoldTests {
    @Test func aLongPressHintsAtAboutHalfwayThenTogglesOnce() {
        let h = HoldProbe()
        #expect(h.down())
        h.wait(0.25)
        #expect(h.poll() == nil)
        h.wait(0.25)
        #expect(h.poll() == .hint)
        #expect(h.poll() == nil)
        h.wait(0.4)
        #expect(h.poll() == nil)
        h.wait(0.1)
        #expect(h.poll() == .toggle)
        h.wait(2)
        #expect(h.poll() == nil)
        #expect(!h.up())
        #expect(h.hold.held == nil)
        #expect(h.poll() == nil)
    }

    @Test func aLateTimerStillGetsTheToggle() {
        let h = HoldProbe()
        #expect(h.down(VirtualKey.rightShift))
        h.wait(1.4)
        #expect(h.poll() == .toggle)
        #expect(h.poll() == nil)
    }

    @Test func aTapIsNoLongPress() {
        let h = HoldProbe()
        #expect(h.down())
        h.wait(0.15)
        #expect(!h.up())
        h.wait(1)
        #expect(h.poll() == nil)
        #expect(h.poll() == nil)
    }

    @Test func releasedBeforeTheToggleNothingHappens() {
        let h = HoldProbe()
        #expect(h.down())
        h.wait(0.6)
        #expect(h.poll() == .hint)
        h.wait(0.3)
        #expect(!h.up())
        h.wait(0.3)
        #expect(h.poll() == nil)
    }

    @Test func shiftWithALetterNeverToggles() {
        let h = HoldProbe()
        #expect(h.down())
        h.wait(0.1)
        h.key()
        h.wait(1)
        #expect(h.poll() == nil)
        _ = h.up()
        #expect(h.down())
        h.wait(0.55)
        #expect(h.poll() == .hint)
        h.key()
        h.wait(1)
        #expect(h.poll() == nil)
    }

    @Test func otherModifiersAreShortcutsNotALongPress() {
        let h = HoldProbe()
        #expect(!h.flags(VirtualKey.leftShift, [.shift, .command]))
        h.wait(1)
        #expect(h.poll() == nil)
        _ = h.up()
        #expect(h.down())
        #expect(!h.flags(VirtualKey.leftOption, [.shift, .option, .leftOption]))
        h.wait(1)
        #expect(h.poll() == nil)
        #expect(!h.flags(VirtualKey.rightShift, [.shift, .control]))
        _ = h.up()
        #expect(h.down())
        #expect(!h.down(VirtualKey.rightShift))
        h.wait(1)
        #expect(h.poll() == nil)
        _ = h.flags(VirtualKey.leftShift, [.capsLock])
        #expect(h.flags(VirtualKey.rightShift, [.shift, .capsLock]))
        h.wait(1.0)
        #expect(h.poll() == .toggle)
    }

    @Test func aShiftClickIsNoLongPress() {
        let h = HoldProbe()
        #expect(h.down())
        h.wait(1.1)
        #expect(h.poll(pointerUsed: true) == nil)
        #expect(h.poll() == nil)
    }

    @Test func aShiftClickBeingAimedIsNoLongPress() {
        let h = HoldProbe()
        #expect(h.down())
        h.move(40, -25)
        h.wait(0.5)
        #expect(h.poll() == nil)
        h.wait(0.5)
        #expect(h.poll() == nil && h.hold.held == nil)
        _ = h.up()
        #expect(h.down())
        h.wait(0.5)
        #expect(h.poll() == .hint)
        h.move(0, 120)
        h.wait(0.5)
        #expect(h.poll() == nil && h.hold.held == nil)
        _ = h.up()
        #expect(h.down())
        h.move(2, 2)
        h.wait(0.5)
        #expect(h.poll() == .hint)
        h.move(-1, 1)
        h.wait(0.5)
        #expect(h.poll() == .toggle)
        #expect(TranslateMode.ShiftHold.pointerSlack < 10)
    }

    @Test func theOtherShiftLetGoStartsNoPress() {
        let h = HoldProbe()
        #expect(h.down())
        h.wait(0.2)
        #expect(!h.flags(VirtualKey.rightShift, .shift))
        h.wait(0.1)
        #expect(!h.flags(VirtualKey.rightShift, .shift))
        h.wait(1)
        #expect(h.poll() == nil && h.hold.held == nil)
        #expect(!h.up())
        #expect(h.down(VirtualKey.rightShift))
        h.wait(1)
        #expect(h.poll() == .toggle)
        _ = h.up(VirtualKey.rightShift)
        #expect(h.down())
        h.key()
        #expect(!h.flags(VirtualKey.rightShift, .shift) && !h.flags(VirtualKey.rightShift, .shift))
        h.wait(1)
        #expect(h.poll() == nil)
    }

    @Test func aReleaseGoneUnseenIsSyncedAgain() {
        let h = HoldProbe()
        #expect(h.down())
        h.hold.cancel()
        h.hold.resync(shiftDown: false)
        #expect(h.down())
        h.wait(1)
        #expect(h.poll() == .toggle)
        h.hold.resync(shiftDown: true)
        #expect(h.hold.held == nil && !h.down())
        #expect(!h.up() && h.down())
    }

    @Test func fnOrStickyKeysNeverToggle() {
        let fnKey: UInt16 = 0x3F
        let h = HoldProbe()
        #expect(!h.flags(VirtualKey.leftShift, [.shift, .function]))
        h.wait(1)
        #expect(h.poll() == nil)
        _ = h.up()
        #expect(h.down())
        #expect(!h.flags(fnKey, [.shift, .function]))
        h.wait(1)
        #expect(h.poll() == nil)
        _ = h.up()
        let sticky = HoldProbe()
        sticky.clock.stickyKeys = true
        #expect(!sticky.down())
        sticky.wait(1.5)
        #expect(sticky.poll() == nil)
        _ = sticky.up()
        sticky.clock.stickyKeys = false
        #expect(sticky.down())
    }

    @Test func theTimesOfTheSpec() {
        #expect(TranslateMode.ShiftHold.hintAfter == 0.5 && TranslateMode.ShiftHold.toggleAfter == 1.0)
    }

    @Test func aTapStillSwitchesTheInputLanguage() {
        let h = HoldProbe()
        let c = Composer(engine: FakeEngine(), actionKey: .enter)
        func switched(_ down: Bool) -> Bool {
            let effects = c.handleFlagsChanged(keyCode: VirtualKey.leftShift, modifiers: down ? .shift : [], timestamp: h.clock.now)
            return effects.contains { if case .inputLanguageChanged = $0 { return true } else { return false } }
        }
        #expect(!switched(true))
        #expect(h.down())
        h.wait(0.2)
        #expect(switched(false) && c.inputLanguage == .english)
        #expect(!h.up())
        h.wait(1)
        #expect(h.poll() == nil)

        #expect(!switched(true))
        #expect(h.down())
        h.wait(1.0)
        #expect(h.poll() == .toggle)
        h.wait(0.1)
        #expect(!switched(false) && c.inputLanguage == .english)
        #expect(!h.up())
    }
}

struct TranslateModeComposerTests {
    let english = TranslateMode.Session(target: .english)
    let shiftEnter = KeyEvent(keyCode: VirtualKey.returnKey, characters: "\r", modifiers: .shift)
    let hello = ConversionResult(translations: [Translation(language: .english, line: CandidateLine("Hello"))])

    func composer(_ session: TranslateMode.Session? = TranslateMode.Session(target: .english)) -> (Composer, FakeEngine) {
        let engine = FakeEngine()
        let c = Composer(engine: engine, actionKey: .enter)
        c.commands = Command.builtins
        if let session { _ = c.setTranslateMode(session) }
        return (c, engine)
    }

    @discardableResult
    func type(_ text: String, _ c: Composer) -> [Composer.Effect] {
        text.flatMap { c.handleKeyDown($0 == " " ? spaceKey : k(String($0))).effects }
    }

    func request(_ effects: [Composer.Effect]) -> (input: String, session: TranslateMode.Session, id: Int)? {
        for effect in effects {
            if case let .startTranslateMode(input, session, id) = effect { return (input, session, id) }
        }
        return nil
    }

    func notices(_ effects: [Composer.Effect]) -> [String] {
        effects.compactMap { if case let .notice(text) = $0 { return text } else { return nil } }
    }

    func draftNihao(_ c: Composer) {
        type("nihao", c)
        _ = c.handleKeyDown(spaceKey)
    }

    @Test func pinyinCollectsIntoADraftShownAsTyped() {
        let (c, _) = composer()
        type("nihao", c)
        #expect(c.markedText == "nihao" && c.wantsPanel)
        let space = c.handleKeyDown(spaceKey)
        #expect(commits(space).isEmpty && c.draft == "你好" && c.phase == .drafting)
        #expect(c.markedText == "你好" && c.inModeComposition && c.wantsPanel)
        type("wo", c)
        _ = c.handleKeyDown(spaceKey)
        #expect(c.draft == "你好我" && c.markedText == "你好我")
    }

    @Test func returnTranslatesAndInsertsWithNoCandidates() {
        let (c, _) = composer()
        draftNihao(c)
        let enter = c.handleKeyDown(enterKey)
        let sent = request(enter.effects)
        #expect(enter.handled && sent?.input == "你好" && sent?.session == english && commits(enter).isEmpty)
        #expect(c.markedText == "你好" && c.choices.isEmpty && c.wantsPanel)
        #expect(commits(c.receive(hello, isFinal: false, id: sent!.id)).isEmpty && c.markedText == "你好" && c.wantsPanel)
        let done = c.receive(hello, isFinal: true, id: sent!.id)
        #expect(commits(done) == ["Hello"] && c.phase == .idle && c.draft.isEmpty && c.markedText.isEmpty && c.choices.isEmpty)
        #expect(!c.handleKeyDown(enterKey).handled)
        draftNihao(c)
        #expect(c.draft == "你好")
    }

    @Test func returnWhilePinyinIsTypedPicksItFirst() {
        let (c, _) = composer()
        type("nihao", c)
        let enter = c.handleKeyDown(enterKey)
        #expect(request(enter.effects)?.input == "你好" && commits(enter).isEmpty)
    }

    @Test func aModelThatIgnoredTheFormatStillGoesIn() {
        let (c, _) = composer()
        draftNihao(c)
        let id = request(c.handleKeyDown(enterKey).effects)!.id
        #expect(commits(c.receive(ConversionResult(versions: [CandidateLine("Hi")]), isFinal: true, id: id)) == ["Hi"])
    }

    @Test func shiftReturnInsertsAsTyped() {
        let (c, _) = composer()
        draftNihao(c)
        let asTyped = c.handleKeyDown(shiftEnter)
        #expect(commits(asTyped) == ["你好"] && request(asTyped.effects) == nil && c.phase == .idle)
        type("nihao", c)
        let typed = c.handleKeyDown(shiftEnter)
        #expect(commits(typed) == ["你好"] && request(typed.effects) == nil)
    }

    @Test func escapeWhileTranslatingCancelsAndKeepsTheDraft() {
        let (c, _) = composer()
        draftNihao(c)
        let id = request(c.handleKeyDown(enterKey).effects)!.id
        let esc = c.handleKeyDown(escKey)
        #expect(esc.effects.contains(.cancelConversion) && commits(esc).isEmpty)
        #expect(c.phase == .drafting && c.draft == "你好" && c.markedText == "你好")
        #expect(c.receive(hello, isFinal: true, id: id).isEmpty && c.draft == "你好")
        #expect(request(c.handleKeyDown(enterKey).effects)?.input == "你好")
    }

    @Test func typingOnWhileTranslatingStopsItAndGoesOn() {
        let (c, _) = composer()
        draftNihao(c)
        _ = c.handleKeyDown(enterKey)
        let typed = c.handleKeyDown(k("w"))
        #expect(typed.effects.contains(.cancelConversion) && c.phase == .drafting && c.markedText == "你好w")
        type("o", c)
        _ = c.handleKeyDown(spaceKey)
        _ = c.handleKeyDown(enterKey)
        let asTyped = c.handleKeyDown(shiftEnter)
        #expect(commits(asTyped) == ["你好我"] && asTyped.effects.contains(.cancelConversion))
    }

    @Test func deleteWhileTranslatingStopsItAndDeletes() {
        let (onDraft, _) = composer()
        draftNihao(onDraft)
        _ = onDraft.handleKeyDown(backspaceKey)
        #expect(onDraft.draft == "你")
        let (c, _) = composer()
        draftNihao(c)
        let id = request(c.handleKeyDown(enterKey).effects)!.id
        let delete = c.handleKeyDown(backspaceKey)
        #expect(delete.handled && delete.effects.contains(.cancelConversion) && commits(delete).isEmpty)
        #expect(c.phase == .drafting && c.draft == onDraft.draft && c.markedText == "你")
        #expect(c.receive(hello, isFinal: true, id: id).isEmpty && c.draft == "你")
        #expect(request(c.handleKeyDown(enterKey).effects)?.input == "你")
    }

    @Test func aFailureKeepsTheDraftAndReturnRetries() {
        let (c, _) = composer()
        draftNihao(c)
        let first = request(c.handleKeyDown(enterKey).effects)!.id
        let failed = c.fail("网络连接失败", id: first)
        #expect(notices(failed) == [TranslateMode.Messages.chinese.failed("网络连接失败")] && commits(failed).isEmpty)
        #expect(notices(failed).first?.contains("网络连接失败") == true && notices(failed).first?.contains("\n") == false)
        #expect(c.phase == .drafting && c.draft == "你好" && c.markedText == "你好")
        let retry = request(c.handleKeyDown(enterKey).effects)
        #expect(retry?.input == "你好" && retry!.id != first)
        let none = c.receive(.empty, isFinal: true, id: retry!.id)
        #expect(notices(none) == [TranslateMode.Messages.chinese.failed(c.messages.noResult)] && c.draft == "你好")
    }

    @Test func typingInTheTargetLanguageGoesInAsTyped() {
        let (c, _) = composer()
        c.setInputMode(.english)
        let letter = c.handleKeyDown(k("h"))
        #expect(!letter.handled && c.draft.isEmpty && c.markedText.isEmpty && !c.inModeComposition)
        #expect(!c.handleKeyDown(enterKey).handled)
    }

    @Test func aDraftAlreadyInTheTargetLanguageGoesInAsTyped() {
        let (c, _) = composer()
        type("2026", c)
        #expect(c.draft == "2026")
        let enter = c.handleKeyDown(enterKey)
        #expect(commits(enter) == ["2026"] && request(enter.effects) == nil)
    }

    @Test func fromEnglishIntoChinese() {
        let (c, _) = composer(TranslateMode.Session(target: .chinese))
        c.setInputMode(.english)
        #expect(!c.handleKeyDown(spaceKey).handled && c.draft.isEmpty)
        type("hello world", c)
        #expect(c.draft == "hello world" && c.markedText == "hello world")
        #expect(request(c.handleKeyDown(enterKey).effects)?.input == "hello world")
    }

    @Test func noAIInsertsAsTypedSecureInputKeepsTheDraft() {
        let (c, _) = composer()
        c.aiRefusal = { "AI is off in this app" }
        draftNihao(c)
        let refused = c.handleKeyDown(enterKey)
        #expect(commits(refused) == ["你好"] && notices(refused.effects) == ["AI is off in this app"] && request(refused.effects) == nil)

        c.aiRefusal = { nil }
        draftNihao(c)
        c.secureInputActive = { true }
        let secure = c.handleKeyDown(enterKey)
        #expect(commits(secure).isEmpty && request(secure.effects) == nil && c.draft == "你好" && c.phase == .drafting)
        #expect(notices(secure.effects) == [c.translateModeMessages.failed(c.translateModeMessages.secureInput)])
        c.secureInputActive = { false }
        #expect(request(c.handleKeyDown(enterKey).effects)?.input == "你好")
        _ = c.handleKeyDown(escKey)
        _ = c.handleKeyDown(escKey)
        c.secureInputActive = { true }
        type("nihao", c)
        #expect(commits(c.handleKeyDown(spaceKey)) == ["你好"] && c.draft.isEmpty)
    }

    @Test func turnedOffItsDraftGoesInAndTypingIsAsBefore() {
        let (c, _) = composer()
        draftNihao(c)
        type("wo", c)
        #expect(commits(c.setTranslateMode(nil)) == ["你好我"] && c.translateMode == nil && c.phase == .idle)
        type("nihao", c)
        #expect(commits(c.handleKeyDown(spaceKey)) == ["你好"] && c.markedText.isEmpty)
        let (d, _) = composer()
        type("@impr", d)
        _ = d.handleKeyDown(KeyEvent(keyCode: VirtualKey.tab, characters: "\t"))
        #expect(commits(d.setTranslateMode(nil)).isEmpty && d.draft == "@improve ")
    }

    @Test func theLanguageTypedHasNoSayInTheTarget() {
        var config = Config.default
        config.setOrder([Language.chinese, .english])
        config.setOrder([OutputLanguage.english, .chinese])
        var state = TranslateMode.State()
        let (c, _) = composer(nil)
        c.setInputMode(.english)
        let session = state.enter(last: nil, config: config)
        #expect(session == english)
        _ = c.setTranslateMode(session)
        #expect(!c.handleKeyDown(k("h")).handled && c.draft.isEmpty && c.markedText.isEmpty)
        c.setInputMode(.chinese)
        draftNihao(c)
        #expect(c.markedText == "你好")
    }

    @Test func theChip() throws {
        #expect(composer(nil).0.translateModeChip() == nil)
        let (c, _) = composer()
        let chip = try #require(c.translateModeChip())
        #expect(chip.text == "中 → 英" && chip.sourceText == "中" && chip.targetText == "英" && chip.choices == nil)
        #expect(c.shiftTapped().contains(.inputLanguageChanged(.english)) && c.translateModeChip()?.text == "英 → 英")
        _ = c.shiftTapped()
        #expect(c.translateModeChip()?.text == "中 → 英")
        let ja = OutputLanguage("ja")
        let list = try #require(c.translateModeChip(choices: [.english, ja, .chinese]))
        #expect(list.choices == [.english, ja, .chinese] && list.checks(.english) && !list.checks(ja) && !list.checks(.chinese))
        #expect(list.choice(at: 1) == ja && list.choice(at: 3) == nil && list.choice(at: -1) == nil && chip.choice(at: 0) == nil)
        #expect(TranslateMode.Chip(source: .english, target: .chinese).text == "英 → 中")
        #expect(TranslateMode.Chip(source: .chinese, target: OutputLanguage("zh-Hant")).text == "中 → 繁")
    }

    @Test func aClickOnTheSourceIsATapOfShift() {
        let (a, _) = composer(), (b, _) = composer()
        draftNihao(a)
        draftNihao(b)
        type("wo", a)
        type("wo", b)
        let tap = a.handleFlagsChanged(keyCode: VirtualKey.leftShift, modifiers: .shift, timestamp: 1)
            + a.handleFlagsChanged(keyCode: VirtualKey.leftShift, modifiers: [], timestamp: 1.1)
        let click = b.shiftTapped()
        #expect(!tap.isEmpty && tap == click)
        #expect(a.inputLanguage == .english && b.inputLanguage == .english && a.markedText == b.markedText && a.draft == b.draft)
        let (one, _) = composer()
        one.inputLanguages = [.chinese]
        #expect(one.shiftTapped().isEmpty && one.inputLanguage == .chinese)
    }

    @Test func anotherTargetKeepsTheDraft() {
        let (c, _) = composer()
        draftNihao(c)
        let japanese = TranslateMode.Session(target: OutputLanguage("ja"))
        let picked = c.setTranslateMode(japanese)
        #expect(commits(picked).isEmpty && picked.contains(.updateMarkedText))
        #expect(c.draft == "你好" && c.markedText == "你好" && c.translateModeChip()?.text == "中 → 日")
        let sent = request(c.handleKeyDown(enterKey).effects)
        #expect(sent?.session == japanese && sent?.input == "你好")
    }

    @Test func typedOutWhereResultsAre() {
        let (c, _) = composer()
        c.typesResults = true
        draftNihao(c)
        let id = request(c.handleKeyDown(enterKey).effects)!.id
        #expect(c.receive(hello, isFinal: true, id: id).contains(.typeOut("Hello")))
    }

    @Test func offNothingChanges() {
        let (c, _) = composer(nil)
        type("nihao", c)
        #expect(c.markedText == "nihao" && !c.inModeComposition)
        #expect(commits(c.handleKeyDown(spaceKey)) == ["你好"])
        #expect(!c.handleKeyDown(enterKey).handled)
    }

    @Test func noCommandForIt() {
        #expect(!Command.builtins.contains { $0.name == "mode" || $0.name == "exit" })
    }
}

struct TranslateModeToneTests {
    func config(_ profiles: [String: AppProfile] = [:]) -> Config {
        var config = Config.default
        config.appProfiles = profiles
        return config
    }

    @Test func legacyPerAppStylesCannotOverrideTheAppClass() throws {
        let source = #"{"appProfiles":{"com.example.notes":{"rewriteStyles":["正式"]},"com.apple.mail":{"rewriteStyles":["口语"]},"com.tencent.xinWeChat":{"rewriteStyles":["正式"]}}}"#
        let legacy = try JSONDecoder().decode(Config.self, from: Data(source.utf8))
        #expect(TranslateMode.tone(app: "com.example.notes", config: legacy) == .natural)
        #expect(TranslateMode.tone(app: "com.apple.mail", config: legacy) == .formal)
        #expect(TranslateMode.tone(app: "com.tencent.xinWeChat", config: legacy) == .casual)
    }

    @Test func byTheKindOfApp() {
        let chats = ["com.tencent.xinWeChat", "com.tinyspeck.slackmacgap", "com.apple.MobileSMS", "ru.keepcoder.Telegram",
                     "com.hnc.Discord", "com.microsoft.teams2"]
        let mail = ["com.apple.mail", "com.microsoft.Outlook", "com.readdle.SparkDesktop"]
        #expect(chats.allSatisfy { TranslateMode.tone(app: $0, config: config()) == .casual })
        #expect(mail.allSatisfy { TranslateMode.tone(app: $0, config: config()) == .formal })
        #expect(TranslateMode.tone(app: "com.apple.TextEdit", config: config()) == .natural)
        #expect(TranslateMode.tone(app: nil, config: config()) == .natural)
    }

    @Test(arguments: ["net.whatsapp.WhatsApp", "desktop.WhatsApp", "org.whispersystems.signal-desktop", "jp.naver.line.mac",
                      "com.electron.lark", "com.bytedance.lark", "com.bytedance.macos.feishu", "com.larksuite.larkApp"])
    func moreMessagingAppsAreChatApps(_ app: String) {
        for id in [app, app.lowercased(), app.uppercased()] {
            #expect(AppClass(app: id) == .chat, "\(id)")
            #expect(TranslateMode.tone(app: id, config: config()) == .casual, "\(id)")
            #expect(SuggestionsAppClass(app: id, terminal: false) == .chat, "\(id)")
        }
    }

    @Test func theRequestSaysTheTone() {
        let request = Prompt.translateModeRequest(for: "你好", target: .english, tone: .casual, config: .default)
        #expect(request.system[0].text.hasSuffix("- " + AppTone.casual.rule))
        #expect(AppTone.allCases.map(\.rule).count == Set(AppTone.allCases.map(\.rule)).count)
    }
}

final class StateProbe {
    var state = TranslateMode.State()
    let config: Config
    var last: OutputLanguage?
    init(_ config: Config) { self.config = config }

    func activated(_ app: String?) -> TranslateMode.State.Transition { state.activated(app: app, last: last, config: config) }
    @discardableResult
    func enter() -> TranslateMode.Session? { state.enter(last: last, config: config) }
    func leave() { state.leave() }
    func retarget(_ target: OutputLanguage) -> TranslateMode.Session? { state.retarget(target) }
    func appActivated(_ app: String?) -> TranslateMode.State.Transition { state.appActivated(app, config: config) }
    var isOn: Bool { state.isOn }
}

struct TranslateModeStateTests {
    let wechat = "com.tencent.xinWeChat", notes = "com.apple.Notes", mail = "com.apple.mail", slack = "com.tinyspeck.slackmacgap"
    let finder = "com.apple.finder"
    let english = TranslateMode.Session(target: .english)

    var config: Config {
        var config = Config.default
        config.setOrder([Language.chinese, .english])
        config.setOrder([OutputLanguage.english, .chinese])
        return config
    }

    @Test func anotherAppLeavesTheMode() {
        let s = StateProbe(config)
        #expect(s.activated(notes) == .unchanged)
        #expect(s.enter() == english && s.isOn)
        #expect(s.activated(notes) == .unchanged && s.isOn)
        #expect(s.activated("COM.APPLE.NOTES") == .unchanged && s.isOn)
        #expect(s.activated(mail) == .left(english) && !s.isOn)
        #expect(s.activated(notes) == .unchanged && !s.isOn)
    }

    @Test func anotherAppActiveLeavesTheModeFieldOrNot() {
        let s = StateProbe(config)
        _ = s.activated(notes)
        s.enter()
        #expect(s.appActivated(notes) == .unchanged && s.isOn)
        #expect(s.appActivated(finder) == .left(english) && !s.isOn)
        #expect(s.appActivated(notes) == .unchanged && s.activated(notes) == .unchanged && !s.isOn)
        s.enter()
        #expect(s.activated(mail) == .left(english) && s.appActivated(mail) == .unchanged && !s.isOn)
        s.enter()
        #expect(s.appActivated(notes) == .left(english) && s.activated(notes) == .unchanged && !s.isOn)
        #expect(s.appActivated(finder) == .unchanged)
    }

    @Test func anAppThatTranslatesAlwaysBecomingActive() {
        var config = config
        config.appProfiles = [wechat: AppProfile(translateAlways: true)]
        let s = StateProbe(config)
        _ = s.activated(notes)
        s.enter()
        #expect(s.appActivated(wechat) == .unchanged && s.activated(wechat) == .unchanged && s.state.session == english)
        #expect(s.appActivated(finder) == .left(english) && !s.isOn)
        #expect(s.appActivated(wechat) == .unchanged && !s.isOn)
        #expect(s.activated(wechat) == .entered(english))
        s.leave()
        #expect(s.appActivated(wechat) == .unchanged && s.activated(wechat) == .unchanged && !s.isOn)
    }

    @Test func throughAnAppThatTranslatesAlwaysAndBack() {
        var config = config
        config.appProfiles = [wechat: AppProfile(translateAlways: true)]
        let s = StateProbe(config)
        _ = s.activated(notes)
        s.enter()
        #expect(s.appActivated(wechat) == .unchanged && s.isOn)
        #expect(s.activated(notes) == .left(english) && !s.isOn)
        s.enter()
        #expect(s.appActivated(wechat) == .unchanged && s.isOn)
        #expect(s.appActivated(notes) == .left(english) && s.activated(notes) == .unchanged && !s.isOn)
        s.enter()
        #expect(s.appActivated(wechat) == .unchanged && s.activated(wechat) == .unchanged && s.isOn)
        #expect(s.activated(notes) == .left(english) && !s.isOn)
    }

    @Test func aTargetRemovedInTheSettingsGivesWayToTheFirst() throws {
        let ja = OutputLanguage("ja")
        var state = TranslateMode.State()
        #expect(!state.follow(outputs: [.english]) && !state.isOn)
        var config = Config.default
        config.setOrder([OutputLanguage.english, ja, .chinese])
        state.enter(last: ja, config: config)
        #expect(!state.follow(outputs: [.chinese, ja]) && state.session?.target == ja)
        let c = Composer(engine: FakeEngine(), actionKey: .enter)
        _ = c.setTranslateMode(state.session)
        type("nihao", c)
        _ = c.handleKeyDown(spaceKey)
        #expect(state.follow(outputs: [.english, .chinese], inputs: [.chinese, .english]) && state.session == english)
        #expect(commits(c.setTranslateMode(state.session)).isEmpty && c.draft == "你好" && c.translateModeChip()?.text == "中 → 英")
        #expect(state.follow(outputs: []) && !state.isOn)
        state.enter(last: ja, config: config)
        #expect(state.follow(outputs: [.english, .chinese], inputs: config.inputLanguages) && state.session?.target == .chinese)
    }

    func type(_ text: String, _ c: Composer) {
        for ch in text { _ = c.handleKeyDown(k(String(ch))) }
    }

    @Test func anAppThatTranslatesAlways() {
        var config = config
        config.appProfiles = [wechat: AppProfile(translateAlways: true), slack: AppProfile(translateAlways: true)]
        let s = StateProbe(config)
        #expect(s.activated(notes) == .unchanged && !s.isOn)
        #expect(s.activated(wechat) == .entered(english) && s.isOn)
        s.leave()
        #expect(s.activated(wechat) == .unchanged && !s.isOn)
        #expect(s.activated(notes) == .unchanged)
        #expect(s.activated(wechat) == .entered(english))
        #expect(s.activated(slack) == .unchanged && s.state.session == english)
        #expect(s.activated(notes) == .left(english) && !s.isOn)
    }

    @Test func aProfileThatDoesntSaySoIsAnyApp() {
        var config = config
        config.appProfiles = [wechat: AppProfile(translateAlways: false)]
        let s = StateProbe(config)
        _ = s.activated(notes)
        s.enter()
        #expect(s.activated(wechat) == .left(english))
    }

    @Test func theTargetIsTheLastPickElseTheFirstOutputLanguage() {
        let ja = OutputLanguage("ja")
        #expect(TranslateMode.target(last: nil, outputs: [.english, .chinese]) == .english)
        #expect(TranslateMode.target(last: nil, outputs: [.chinese, .english]) == .chinese)
        #expect(TranslateMode.target(last: nil, outputs: [OutputLanguage("zh-Hant")]) == OutputLanguage("zh-Hant"))
        #expect(TranslateMode.target(last: ja, outputs: [.english, ja, .chinese]) == ja)
        #expect(TranslateMode.target(last: .chinese, outputs: [.english, .chinese]) == .chinese)
        #expect(TranslateMode.target(last: ja, outputs: [.english, .chinese]) == .english)
        #expect(TranslateMode.target(last: ja, outputs: []) == nil && TranslateMode.target(last: nil, outputs: []) == nil)
        let s = StateProbe(config)
        #expect(s.enter() == english)
        s.leave()
        s.last = .chinese
        #expect(s.enter() == TranslateMode.Session(target: .chinese))
        s.leave()
        s.last = ja
        #expect(s.enter() == english)
        var only = Config.default
        only.setOrder([OutputLanguage.chinese])
        #expect(StateProbe(only).enter() == TranslateMode.Session(target: .chinese))
    }

    @Test func anAppThatTranslatesAlwaysUsesTheLastPick() {
        var config = config
        config.appProfiles = [wechat: AppProfile(translateAlways: true)]
        let s = StateProbe(config)
        s.last = .chinese
        _ = s.activated(notes)
        #expect(s.activated(wechat) == .entered(TranslateMode.Session(target: .chinese)))
    }

    @Test func anotherTargetPickedWhileOn() {
        let s = StateProbe(config)
        #expect(s.retarget(.chinese) == nil && !s.isOn)
        s.enter()
        let japanese = TranslateMode.Session(target: OutputLanguage("ja"))
        #expect(s.retarget(OutputLanguage("ja")) == japanese && s.state.session == japanese)
        s.leave()
        #expect(s.enter() == english)
    }

    @Test func translateAlwaysIsKeptInTheConfig() throws {
        #expect(AppProfile().isEmpty && !AppProfile(translateAlways: true).isEmpty && AppProfile(translateAlways: false).isEmpty)
        let data = try JSONEncoder().encode(AppProfile(translateAlways: true))
        #expect(String(decoding: data, as: UTF8.self) == #"{"translateAlways":true}"#)
        #expect(try JSONDecoder().decode(AppProfile.self, from: data) == AppProfile(translateAlways: true))
        #expect(try JSONDecoder().decode(AppProfile.self, from: Data(#"{"translateAlways":"yes","noAI":true}"#.utf8)) == AppProfile(noAI: true))
        #expect(String(decoding: try JSONEncoder().encode(AppProfile(noAI: true)), as: UTF8.self) == #"{"noAI":true}"#)
        var config = Config.default
        config.appProfiles = [wechat: AppProfile(translateAlways: true)]
        let again = try JSONDecoder().decode(Config.self, from: JSONEncoder().encode(config))
        #expect(again.profile(for: wechat)?.translateAlways == true)
    }

    @Test func theChipsNamesAndTags() {
        #expect(TranslateMode.short(OutputLanguage("bn")) == "孟加拉" && TranslateMode.short(OutputLanguage("zh-Hant")) == "繁")
        #expect(TranslateMode.tag(.english) == "EN" && TranslateMode.tag(.chinese) == "ZH" && TranslateMode.tag(OutputLanguage("zh-Hant")) == "ZH-HANT")
        let chip = TranslateMode.Chip(source: .chinese, target: .english)
        #expect(chip.text == "中 → 英" && chip.sourceTag == "ZH" && chip.targetTag == "EN")
        #expect(TranslateMode.Chip(source: .korean, target: OutputLanguage("ja")).sourceTag == "KO")
    }
}

struct TranslateModeRequestTests {
    var english: Config {
        var config = Config.default
        config.setOrder([OutputLanguage.english, .chinese])
        return config
    }

    @Test func aRequestOfItsOwnNextToEveryOther() throws {
        let input = "我今天有点不舒服"
        let request = Prompt.translateModeRequest(for: input, target: .english, tone: .natural, config: english)
        let golden = PromptGolden.requests()
        #expect(!golden.values.contains(request))
        #expect(golden.values.allSatisfy { $0.system.first?.text != request.system.first?.text })
        let plan = WritingPlan(versions: nil, translations: [.english], styles: [], input: .chinese)
        #expect(request.system.count == 1 && request.system[0].text == Prompt.system(plan) + "\n- " + AppTone.natural.rule)
        #expect(request.system[0].text.contains("EN: <the sentence in English, as a native speaker would most naturally say it>"))
        #expect(request.messages.count == 1 && request.messages[0].role == "user" && request.messages[0].content.first?.text == input)
        #expect(Prompt.request(for: input, mode: .translate, config: english) == golden["en-zh-translate"])
        let url = try #require(Bundle.module.url(forResource: "prompts-release-0.6.3", withExtension: "json", subdirectory: "Fixtures"))
        let fixture = try #require(try JSONSerialization.jsonObject(with: Data(contentsOf: url)) as? [String: Any])
        let now = try #require(try JSONSerialization.jsonObject(with: PromptGolden.json(withoutLiveDataRule: true)) as? [String: Any])
        for name in ["question", "question-about-selection", "edit"] {
            #expect((now[name] as? NSDictionary) == (fixture[name] as? NSDictionary), "\(name) changed")
        }
    }

    @Test func throughTheConverterWithHiddenValues() async throws {
        var settings = english
        settings.provider = .apple
        settings.redaction = RedactionSettings(enabled: true)
        let config = settings
        let model = StubAppleModel(answer: ["EN: Email [EMAIL_1] tomorrow"])
        let converter = Converter(loadConfig: { config }, appleModel: model)
        var updates: [ConversionUpdate] = []
        for try await update in converter.translateMode("明天给 bob@example.com 发邮件", target: .english, app: "com.tencent.xinWeChat") {
            updates.append(update)
        }
        #expect(updates.count == 1 && updates.first?.isFinal == true && updates.first?.hidden == 1)
        #expect(updates.first?.result.translations.first?.line.text == "Email bob@example.com tomorrow")
        let sent = try #require(model.requests.first)
        #expect(!sent.prompt.contains("bob@example.com") && sent.prompt.contains("[EMAIL_1]") && sent.examples.isEmpty)
        #expect(sent.instructions.contains(AppTone.casual.rule) && !sent.instructions.contains(AppTone.natural.rule))
        var again: ConversionUpdate?
        for try await update in converter.translateMode("明天给 bob@example.com 发邮件", target: .english, app: "com.tencent.xinWeChat") {
            again = update
        }
        #expect(again?.fromCache == true && model.requests.count == 1)
        for try await _ in converter.convert("明天给 bob@example.com 发邮件", mode: .translate) {}
        #expect(model.requests.count == 2 && !(model.requests.last?.instructions.contains("Tone of the translation") ?? true))
    }

    @Test func nothingIsSentFromAnAppWithNoAI() async {
        var settings = english
        settings.provider = .apple
        settings.appProfiles = ["com.example.secret": AppProfile(noAI: true)]
        let config = settings
        let model = StubAppleModel(answer: ["EN: Hi"])
        let converter = Converter(loadConfig: { config }, appleModel: model)
        await #expect(throws: AppProfile.Refusal.noAI) {
            for try await _ in converter.translateMode("你好", target: .english, app: "com.example.secret") {}
        }
        #expect(model.requests.isEmpty)
    }
}

extension ShiftHoldTests {
    @Test func sideBitsAreNoOtherModifier() {
        let h = HoldProbe()
        #expect(h.flags(VirtualKey.leftShift, [.shift, .leftShift]))
        let k = HoldProbe()
        #expect(!k.flags(VirtualKey.leftShift, [.shift, .leftShift, .command, .leftCommand]))
    }
}

extension HoldProbe {
    @discardableResult
    func twice(_ keyCode: UInt16, _ modifiers: KeyModifiers) -> (first: Bool, again: Bool) {
        let first = flags(keyCode, modifiers)
        wait(0.015)
        return (first, flags(keyCode, modifiers))
    }
    func downTwice(_ keyCode: UInt16 = VirtualKey.leftShift) -> (first: Bool, again: Bool) {
        twice(keyCode, keyCode == VirtualKey.rightShift ? [.shift, .rightShift] : [.shift, .leftShift])
    }
    func upTwice(_ keyCode: UInt16 = VirtualKey.leftShift) -> (first: Bool, again: Bool) { twice(keyCode, []) }
}

extension ShiftHoldTests {
    @Test func aLongPressInAnElectronApp() {
        let h = HoldProbe()
        #expect(h.downTwice() == (true, false))
        #expect(h.hold.held != nil)
        h.wait(0.485)
        #expect(h.poll() == .hint)
        h.wait(0.5)
        #expect(h.poll() == .toggle)
        h.wait(0.28)
        #expect(h.poll() == nil)
        #expect(h.upTwice() == (false, false))
        #expect(h.hold.held == nil)
        h.wait(1)
        #expect(h.poll() == nil)
        #expect(h.downTwice() == (true, false))
        h.wait(1.0)
        #expect(h.poll() == .toggle)
    }

    @Test func aTapInAnElectronApp() {
        let h = HoldProbe()
        let c = Composer(engine: FakeEngine(), actionKey: .enter)
        var switches = 0
        func both(_ keyCode: UInt16, _ modifiers: KeyModifiers, at timestamp: TimeInterval) {
            _ = h.flags(keyCode, modifiers)
            switches += c.handleFlagsChanged(keyCode: keyCode, modifiers: modifiers, timestamp: timestamp)
                .filter { if case .inputLanguageChanged = $0 { return true } else { return false } }.count
        }
        let pressed = h.clock.now
        both(VirtualKey.leftShift, [.shift, .leftShift], at: pressed)
        h.wait(0.015)
        both(VirtualKey.leftShift, [.shift, .leftShift], at: pressed)
        h.wait(0.1)
        let released = h.clock.now
        both(VirtualKey.leftShift, [], at: released)
        h.wait(0.015)
        both(VirtualKey.leftShift, [], at: released)
        h.wait(1)
        #expect(h.poll() == nil && h.hold.held == nil)
        #expect(switches == 1 && c.inputLanguage == .english)
    }

    @Test func shiftWithALetterInAnElectronApp() {
        let h = HoldProbe()
        #expect(h.downTwice() == (true, false))
        h.wait(0.2)
        h.key()
        h.wait(1)
        #expect(h.poll() == nil)
        _ = h.upTwice()
        #expect(h.down())
        h.key()
        #expect(!h.down())
        h.wait(1.2)
        #expect(h.poll() == nil && h.hold.held == nil)
        _ = h.upTwice()
    }

    @Test func aShiftClickInAnElectronApp() {
        let h = HoldProbe()
        _ = h.downTwice()
        h.wait(1.0)
        #expect(h.poll(pointerUsed: true) == nil)
        #expect(h.poll() == nil)
        _ = h.upTwice()
        _ = h.downTwice()
        h.move(60, 10)
        h.wait(0.5)
        #expect(h.poll() == nil && h.hold.held == nil)
        h.wait(0.5)
        #expect(h.poll() == nil)
        _ = h.upTwice()
    }

    @Test func shortcutsInAnElectronApp() {
        let leftCommand: UInt16 = 0x37
        let h = HoldProbe()
        _ = h.downTwice()
        #expect(h.twice(leftCommand, [.shift, .leftShift, .command, .leftCommand]) == (false, false))
        #expect(h.twice(leftCommand, [.shift, .leftShift]) == (false, false))
        h.wait(1.2)
        #expect(h.poll() == nil && h.hold.held == nil)
        _ = h.upTwice()
        #expect(h.twice(leftCommand, [.command, .leftCommand]) == (false, false))
        #expect(h.twice(VirtualKey.leftShift, [.shift, .leftShift, .command, .leftCommand]) == (false, false))
        h.wait(1.2)
        #expect(h.poll() == nil)
        #expect(h.twice(leftCommand, [.shift, .leftShift]) == (false, false))
        h.wait(1.2)
        #expect(h.poll() == nil)
    }

    @Test func stickyKeysInAnElectronApp() {
        let h = HoldProbe()
        h.clock.stickyKeys = true
        #expect(h.downTwice() == (false, false))
        h.wait(1.5)
        #expect(h.poll() == nil)
        _ = h.upTwice()
    }

    @Test func theOtherShiftInAnElectronApp() {
        let h = HoldProbe()
        _ = h.downTwice()
        #expect(h.twice(VirtualKey.rightShift, [.shift, .leftShift, .rightShift]) == (false, false))
        #expect(h.twice(VirtualKey.rightShift, [.shift, .leftShift]) == (false, false))
        h.wait(1.2)
        #expect(h.poll() == nil && h.hold.held == nil)
        _ = h.upTwice()
        #expect(h.downTwice(VirtualKey.rightShift) == (true, false))
        h.wait(1.0)
        #expect(h.poll() == .toggle)
    }

    @Test func aTapHandedOverAgainLate() {
        let h = HoldProbe()
        #expect(h.flags(VirtualKey.leftShift, [.shift, .leftShift]))
        h.wait(0.1)
        #expect(!h.up())
        h.wait(0.2)
        _ = h.flags(VirtualKey.leftShift, [.shift, .leftShift])
        h.wait(0.01)
        #expect(!h.up())
        h.wait(1.2)
        #expect(h.poll() == nil && h.hold.held == nil)

        let f = ModifierFeed()
        let (pressed, released) = (f.now, f.now + 0.1)
        #expect(f.change(VirtualKey.leftShift, [.shift, .leftShift], at: pressed) == [])
        #expect(f.hold.hold.held != nil)
        f.wait(0.1)
        #expect(f.change(VirtualKey.leftShift, [], at: released)?.contains(.inputLanguageChanged(.english)) == true)
        f.wait(0.2)
        #expect(f.change(VirtualKey.leftShift, [.shift, .leftShift], at: pressed) == nil)
        f.wait(0.01)
        #expect(f.change(VirtualKey.leftShift, [], at: released) == nil)
        f.wait(1.2)
        #expect(f.hold.poll() == nil && f.hold.hold.held == nil)
        #expect(f.switches == 1 && f.composer.inputLanguage == .english)
    }

    @Test func aChangeAfterAResyncCountsEvenTheSameAgain() {
        let h = HoldProbe()
        #expect(h.flags(VirtualKey.leftShift, [.shift, .leftShift]))
        h.hold.resync(shiftDown: false)
        #expect(h.flags(VirtualKey.leftShift, [.shift, .leftShift]))
        h.wait(1.0)
        #expect(h.poll() == .toggle)
    }
}

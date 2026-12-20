import Foundation
import Testing
@testable import AllInOneIMECore
import AllInOneIMETestSupport

private final class VoiceMarkRig {
    final class World: @unchecked Sendable {
        var held: Modifiers = []
        var now: TimeInterval = 100
    }

    let world = World()
    let host: FakeHost

    init(_ ui: VoicePanelMarkAcceptanceTests.UI) {
        var config = Config.default
        config.uiLanguage = ui.rawValue
        config.inputLanguages = [.chinese, .english]
        config.defaultInput = .chinese
        config.voiceInput = true
        config.actionKey = .enter
        let fixed = config, world = world
        var services = SessionServices(loadSettings: { fixed })
        services.levelOne = { .engine(FakeEngine()) }
        services.voiceSupported = { true }
        services.isVoiceKeyHeld = { !world.held.subtracting(.capsLock).isEmpty }
        services.keyPressedWithin = { _ in false }
        services.pointerUsedWithin = { _ in false }
        services.pointerMovedWithin = { _ in false }
        services.uptime = { world.now }
        host = FakeHost(services: services)
        host.focus()
    }

    func pressFn() {
        world.held.insert(.function)
        host.modifiers(ModifierChange(key: .function, modifiers: world.held, timestamp: world.now))
    }

    func releaseFn() {
        world.held.remove(.function)
        host.modifiers(ModifierChange(key: .function, modifiers: world.held, timestamp: world.now))
    }

    func wait(_ seconds: TimeInterval) {
        world.now += seconds
        host.fireTimers { (host.timerDelays[$0] ?? 0) <= seconds }
    }

    func listen() throws -> Int {
        pressFn()
        wait(1)
        let id = host.platformActions.compactMap { if case let .startVoice(id, _) = $0 { id } else { nil } }.last
        return try #require(id, "no dictation started: \(host.platformActions)")
    }

    func improveDraft() {
        host.type("@i")
        host.press(FakeHost.tab)
    }

    func pressReturn() {
        host.press(FakeHost.enter)
    }

    func panels(since start: Int = 0) -> [PanelModel] {
        host.outputs.dropFirst(start).compactMap { if case let .panel(model?) = $0 { model } else { nil } }
    }

    func shown() throws -> PanelModel { try #require(host.panel, "no panel shown") }
}

@Suite("Voice input: the panel's mark, status and footer")
struct VoicePanelMarkAcceptanceTests {
    enum UI: String, CaseIterable, Sendable {
        case zh, en

        var listening: String { self == .zh ? "正在听…" : "Listening…" }
        var recognizing: String { self == .zh ? "识别中…" : "Recognizing…" }
        var recognizingWord: String { self == .zh ? "识别中" : "recognizing" }
        var escCancels: String { self == .zh ? "Esc 取消" : "Esc cancel" }
        var listeningFooter: String { self == .zh ? "松开 fn 结束 · Esc 取消" : "Release fn to stop · Esc cancel" }
        var listeningFooterRunNow: String {
            self == .zh ? "松开 fn 结束 · ⏎ 直接执行 · Esc 取消" : "Release fn to stop · ⏎ run now · Esc cancel"
        }
        var sendsOnceRecognized: [String] { self == .zh ? ["识别完", "发送"] : ["send", "once recognized"] }
    }

    enum Heard: String, CaseIterable, Sendable {
        case short, long

        var words: String {
            switch self {
            case .short: "我今天有点不舒服 hello world"
            case .long: String(repeating: "明天的会议改到下午三点 please bring the slides ", count: 25)
            }
        }

        var more: String { words + "还有一件事 one more thing" }
    }

    static func strings(in value: Any) -> [String] {
        if let text = value as? String { return [text] }
        return Mirror(reflecting: value).children.flatMap { strings(in: $0.value) }
    }

    static func dumped(_ model: PanelModel) -> String { strings(in: model).joined(separator: "\n") }

    static func isEmoji(_ scalar: Unicode.Scalar) -> Bool {
        scalar.properties.isEmojiPresentation || scalar.value == 0xFE0F || (0x1F000...0x1FAFF).contains(scalar.value)
    }

    static func expectNoEmoji(_ model: PanelModel, _ when: String, sourceLocation: SourceLocation = #_sourceLocation) {
        let text = dumped(model) + [model.inputLine, model.statusText, model.footerHints.note].compactMap { $0 }.joined()
        let emoji = text.unicodeScalars.filter(isEmoji).map { String($0) }
        #expect(emoji.isEmpty, "\(when): \(emoji) in \(model)", sourceLocation: sourceLocation)
    }

    static func occurrences(of needle: String, in text: String) -> Int { text.components(separatedBy: needle).count - 1 }

    static func expectHeardOnce(_ words: String, in model: PanelModel, _ when: String,
                                sourceLocation: SourceLocation = #_sourceLocation) {
        #expect(model.inputLine?.contains(words) == true, "\(when): not in the input line: \(model.inputLine ?? "none")",
                sourceLocation: sourceLocation)
        #expect(occurrences(of: words, in: dumped(model)) == 1, "\(when): not once in \(model)", sourceLocation: sourceLocation)
        let status = model.statusText ?? ""
        #expect(!status.contains(words) && !status.contains(String(words.prefix(4))), "\(when): in the status: \(status)",
                sourceLocation: sourceLocation)
    }

    static func expectFooterDoesNotRepeatRecognizing(_ model: PanelModel, _ ui: UI,
                                                     sourceLocation: SourceLocation = #_sourceLocation) {
        let drawn = model.footerHints
        let footer = ([model.footer, drawn.note ?? ""] + drawn.hints.map { $0.key + " " + $0.text }).joined(separator: " | ")
        #expect(!footer.lowercased().contains(ui.recognizingWord), "\(footer)", sourceLocation: sourceLocation)
        #expect(model.note == nil || !(model.note ?? "").lowercased().contains(ui.recognizingWord), "\(model.note ?? "")",
                sourceLocation: sourceLocation)
    }

    @Test(arguments: UI.allCases)
    func whileListeningTheStatusIsTheListeningMarkAndListeningAndTheFooterSaysHowToStopAndCancel(_ ui: UI) throws {
        let rig = VoiceMarkRig(ui)
        let id = try rig.listen()
        for heard in ["", Heard.short.words] {
            if !heard.isEmpty { rig.host.send(.voice(.text(heard, id: id))) }
            let model = try rig.shown()
            #expect(Self.strings(in: model).contains(ui.listening) && Self.strings(in: model).contains(model.footer))
            #expect("🎤🎙️".unicodeScalars.allSatisfy(Self.isEmoji))
            #expect(!"⌘⏎⌫⇧⌥→←↑↓▏…·".unicodeScalars.contains(where: Self.isEmoji))
            #expect(model.statusIcon == .listening, "heard \"\(heard)\": \(model)")
            #expect(model.statusText == ui.listening, "heard \"\(heard)\": \(model.status)")
            #expect(model.footer == ui.listeningFooter, "heard \"\(heard)\": \(model.footer)")
        }
        for model in rig.panels() { Self.expectNoEmoji(model, "listening") }
    }

    @Test(arguments: UI.allCases)
    func afterLettingGoTheStatusIsTheRecognizingMarkAndTheFooterOnlySaysEscCancels(_ ui: UI) throws {
        let rig = VoiceMarkRig(ui)
        let id = try rig.listen()
        rig.host.send(.voice(.text(Heard.short.words, id: id)))
        rig.wait(0.5)
        let start = rig.host.outputs.count
        rig.releaseFn()
        #expect(rig.host.composer.voice == .finishing(id: id, text: Heard.short.words), "\(rig.host.composer.voice)")
        let model = try rig.shown()
        #expect(model.statusIcon == .recognizing, "\(model)")
        #expect(model.statusText == ui.recognizing, "\(model.status)")
        Self.expectFooterDoesNotRepeatRecognizing(model, ui)
        #expect(model.footer.contains(ui.escCancels), "\(model.footer)")
        #expect(model.footer.components(separatedBy: " · ").count == 1, "more than Esc: \(model.footer)")
        #expect(model.footerHints.hints.map(\.key) == ["Esc"], "\(model.footerHints)")
        for model in rig.panels(since: start) {
            #expect(model.statusIcon == .recognizing && model.statusText == ui.recognizing, "\(model)")
            Self.expectNoEmoji(model, "recognizing")
        }
    }

    @Test(arguments: UI.allCases)
    func lettingGoBeforeAnythingWasHeardStillShowsRecognizing(_ ui: UI) throws {
        let rig = VoiceMarkRig(ui)
        _ = try rig.listen()
        rig.releaseFn()
        let model = try rig.shown()
        #expect(model.statusIcon == .recognizing && model.statusText == ui.recognizing, "\(model)")
        Self.expectFooterDoesNotRepeatRecognizing(model, ui)
        #expect(model.footer.contains(ui.escCancels), "\(model.footer)")
        Self.expectNoEmoji(model, "recognizing, nothing heard")
    }

    @Test(arguments: UI.allCases, Heard.allCases)
    func theWordsHeardShowOnceInTheInputLineWhileListeningAndRecognizing(_ ui: UI, _ heard: Heard) throws {
        let rig = VoiceMarkRig(ui)
        let id = try rig.listen()
        rig.host.send(.voice(.text(heard.words, id: id)))
        Self.expectHeardOnce(heard.words, in: try rig.shown(), "listening")
        rig.host.send(.voice(.text(heard.more, id: id)))
        Self.expectHeardOnce(heard.more, in: try rig.shown(), "listening, heard more")
        rig.wait(0.5)
        rig.releaseFn()
        Self.expectHeardOnce(heard.more, in: try rig.shown(), "recognizing")
        let refined = heard.more + " 最后"
        rig.host.send(.voice(.text(refined, id: id)))
        Self.expectHeardOnce(refined, in: try rig.shown(), "recognizing, refined")
        for model in rig.panels() {
            #expect(!(model.statusText ?? "").contains(String(heard.words.prefix(4))), "\(model.status)")
            Self.expectNoEmoji(model, "\(heard) words heard")
        }
    }

    @Test(arguments: UI.allCases)
    func afterACommandTheWordsShowOnceAndTheFooterSaysItSendsOnceRecognizedAndEscCancels(_ ui: UI) throws {
        let rig = VoiceMarkRig(ui)
        rig.improveDraft()
        #expect(rig.host.composer.draftCommand != nil, "no command draft: \(rig.host.composer.draft)")
        let id = try rig.listen()
        rig.host.send(.voice(.text(Heard.short.words, id: id)))
        let listening = try rig.shown()
        #expect(listening.statusIcon == .listening && listening.statusText == ui.listening, "\(listening)")
        Self.expectHeardOnce(Heard.short.words, in: listening, "listening after a command")
        #expect(listening.footer == ui.listeningFooterRunNow, "\(listening.footer)")
        rig.pressReturn()
        #expect(rig.host.composer.actsAfterVoice, "⏎ didn't set the command to run once recognized")
        let recognizing = try rig.shown()
        #expect(recognizing.statusIcon == .recognizing && recognizing.statusText == ui.recognizing, "\(recognizing)")
        Self.expectHeardOnce(Heard.short.words, in: recognizing, "recognizing after a command")
        Self.expectFooterDoesNotRepeatRecognizing(recognizing, ui)
        let footer = recognizing.footer.lowercased()
        for words in ui.sendsOnceRecognized + [ui.escCancels] {
            #expect(footer.contains(words.lowercased()), "\(recognizing.footer)")
        }
        for model in rig.panels() { Self.expectNoEmoji(model, "after a command") }
        rig.host.press(FakeHost.escape)
        #expect(rig.host.composer.voice == .off, "\(rig.host.composer.voice)")
        #expect(rig.host.panel?.statusIcon == nil, "\(rig.host.panel.map { "\($0)" } ?? "")")
    }

    enum Off: String, CaseIterable, Sendable {
        case typingPinyin
        case quickTap
        case finalText
        case finalTextAfterACommand
        case escapeWhileRecognizing
        case escapeWhileListening
        case clickWhileListening
    }

    @Test(arguments: UI.allCases, Off.allCases)
    func withVoiceOffThePanelCarriesNoMark(_ ui: UI, _ off: Off) throws {
        let rig = VoiceMarkRig(ui)
        var start = 0
        switch off {
        case .typingPinyin:
            rig.host.type("nihao")
            #expect(rig.host.panel != nil, "no panel for the pinyin")
        case .quickTap:
            rig.pressFn()
            rig.wait(0.05)
            rig.releaseFn()
            rig.wait(1)
        case .finalText, .finalTextAfterACommand:
            if off == .finalTextAfterACommand { rig.improveDraft() }
            let id = try rig.listen()
            rig.host.send(.voice(.text(Heard.short.words, id: id)))
            rig.releaseFn()
            start = rig.host.outputs.count
            rig.host.send(.voice(.finished(Heard.short.words, id: id)))
            if off == .finalTextAfterACommand {
                #expect(rig.host.panel != nil, "the command's panel went away")
            }
        case .escapeWhileRecognizing:
            let id = try rig.listen()
            rig.host.send(.voice(.text(Heard.short.words, id: id)))
            rig.releaseFn()
            start = rig.host.outputs.count
            rig.host.press(FakeHost.escape)
        case .escapeWhileListening:
            let id = try rig.listen()
            rig.host.send(.voice(.text(Heard.short.words, id: id)))
            rig.host.press(FakeHost.escape)
            start = rig.host.outputs.count
            rig.releaseFn()
        case .clickWhileListening:
            let id = try rig.listen()
            rig.host.send(.voice(.text(Heard.short.words, id: id)))
            start = rig.host.outputs.count
            rig.host.send(.pointerDown)
        }
        rig.wait(1)
        #expect(rig.host.composer.voice == .off, "\(off): voice still \(rig.host.composer.voice)")
        #expect(rig.host.panel?.statusIcon == nil, "\(off): \(rig.host.panel.map { "\($0)" } ?? "")")
        for model in rig.panels(since: start) { #expect(model.statusIcon == nil, "\(off): \(model)") }
    }

    @Test func theMarkIsNamedByStateOnly() throws {
        #expect(PanelModel.StatusIcon.allCases.map(\.rawValue) == ["listening", "recognizing"])
        #expect(PanelModel.StatusIcon.allCases.map { String(describing: $0) } == ["listening", "recognizing"])
        let rig = VoiceMarkRig(.en)
        let id = try rig.listen()
        rig.host.send(.voice(.text(Heard.short.words, id: id)))
        let listening = try rig.shown()
        rig.releaseFn()
        let recognizing = try rig.shown()
        #expect(listening.statusIcon?.rawValue == "listening" && recognizing.statusIcon?.rawValue == "recognizing")
        let apple = ["waveform", "mic.", "speaker.wave", "systemname", "systemimage", "symbolname", "sfsymbol", "nsimage",
                     "uiimage"]
        for model in rig.panels() {
            let text = Self.dumped(model).lowercased()
            #expect(!apple.contains { text.contains($0) }, "\(apple.filter { text.contains($0) }) in \(model)")
        }
    }
}

extension VoicePanelMarkAcceptanceTests {
    @Test(arguments: UI.allCases)
    func inWindowsTermsTheTextsStillNameTheRightCtrl(_ ui: UI) {
        let language = ui == .zh ? "zh-Hans" : "en"
        let composer = Composer(engine: FakeEngine(), voiceEnabled: true, actionKey: .enter)
        (composer.modifierRoles, composer.messages) = (.windows, .make(language: language, terms: .windows))
        let ctrl = Key.modifier(.control, .right)
        _ = composer.handleFlagsChanged(key: ctrl, modifiers: [.control, .rightControl], timestamp: 1)
        let tap = composer.handleFlagsChanged(key: ctrl, modifiers: [], timestamp: 1.1)
        let notice = ui == .zh ? "按住右 Ctrl 说话" : "Hold right Ctrl to talk"
        #expect(tap.contains(.notice(notice)), "\(tap)")
        _ = composer.handleFlagsChanged(key: ctrl, modifiers: [.control, .rightControl], timestamp: 2)
        _ = composer.voiceHoldElapsed()
        #expect(composer.voice != .off, "the right Ctrl held didn't dictate")
        let footer = PanelPresenter(config: .default, language: language, terms: .windows).model(for: composer).footer
        #expect(footer == (ui == .zh ? "松开右 Ctrl 结束 · Esc 取消" : "Release right Ctrl to stop · Esc cancel"), "\(footer)")
    }
}

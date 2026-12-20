import Foundation
import Testing
@testable import AllInOneIMECore
import AllInOneIMETestSupport

final class VoiceRig {
    final class World: @unchecked Sendable {
        var held: Modifiers = []
        var keyPressedMeanwhile = false
        var keyPressedAt: TimeInterval?
        var pointerMovedMeanwhile = false
        var clickedMeanwhile = false
        var now: TimeInterval = 100
        var fnKeyAction: FnKeyAction? = .nothing
    }

    let world = World()
    let host: FakeHost
    let engine: ShapeMarkEngine
    let model = OneAtAcceptanceTests.Model()

    init(voiceInput: Bool? = true, shapeCode: String? = nil, settings: Config = .default, ui: String = "en",
         actionKey: ActionKey = .enter, voiceSupported: Bool = true) {
        var config = settings
        config.uiLanguage = ui
        config.inputLanguages = [.chinese, .english]
        config.defaultInput = .chinese
        if let voiceInput { config.voiceInput = voiceInput }
        config.shapeCode = shapeCode
        config.actionKey = actionKey
        config.provider = .apple
        let fixed = config, world = world, engine = ShapeMarkEngine()
        let converter = Converter(loadConfig: { fixed }, loadJargon: { _ in [] }, appleModel: model)
        var services = SessionServices(converter: converter, loadSettings: { fixed })
        services.levelOne = { .engine(engine) }
        services.voiceSupported = { voiceSupported }
        services.fnKeyAction = { world.fnKeyAction }
        services.isVoiceKeyHeld = { !world.held.subtracting(.capsLock).isEmpty }
        services.keyPressedWithin = { seconds in
            world.keyPressedMeanwhile || world.keyPressedAt.map { world.now - seconds <= $0 } == true
        }
        services.pointerUsedWithin = { _ in world.clickedMeanwhile }
        services.pointerMovedWithin = { _ in world.pointerMovedMeanwhile }
        services.uptime = { world.now }
        self.engine = engine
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

    func press(_ side: Key.Side, _ kind: Key.ModifierKind) {
        world.held.formUnion([Modifiers.kind(kind), Modifiers.side(side, of: kind)])
        host.modifiers(ModifierChange(key: .modifier(kind, side), modifiers: world.held, timestamp: world.now))
    }

    func release(_ side: Key.Side, _ kind: Key.ModifierKind) {
        world.held.subtract(Modifiers.side(side, of: kind))
        if world.held.isDisjoint(with: Modifiers.sides(of: kind)) { world.held.remove(Modifiers.kind(kind)) }
        host.modifiers(ModifierChange(key: .modifier(kind, side), modifiers: world.held, timestamp: world.now))
    }

    func wait(_ seconds: TimeInterval) {
        world.now += seconds
        host.fireTimers { (host.timerDelays[$0] ?? 0) <= seconds }
    }

    func listen(sourceLocation: SourceLocation = #_sourceLocation) throws -> Int {
        pressFn()
        wait(1)
        return try #require(dictation, "no dictation started: \(host.platformActions)", sourceLocation: sourceLocation)
    }

    func improveDraft(sourceLocation: SourceLocation = #_sourceLocation) {
        host.type("@i")
        host.press(FakeHost.tab)
        #expect(host.composer.draftCommand != nil, "no command draft: \(host.composer.draft)",
                sourceLocation: sourceLocation)
    }

    var dictationStarted: Bool {
        host.platformActions.contains { if case .startVoice = $0 { true } else { false } }
    }

    var stops: Int {
        host.platformActions.filter { if case .stopVoice = $0 { true } else { false } }.count
    }

    var dictationStopped: Bool { stops > 0 }

    var dictation: Int? {
        host.platformActions.compactMap { if case let .startVoice(id, _) = $0 { id } else { nil } }.last
    }

    var dictationEnded: Bool {
        host.platformActions.contains {
            switch $0 {
            case .stopVoice, .cancelVoice: true
            default: false
            }
        }
    }

    var dictationCancelled: Bool {
        host.platformActions.contains { if case .cancelVoice = $0 { true } else { false } }
    }

    func notices(since start: Int) -> [String] {
        host.outputs.dropFirst(start).flatMap { output -> [String] in
            switch output {
            case let .notice(text): return [text]
            case let .panel(model?):
                return VoicePanelMarkAcceptanceTests.strings(in: model).filter { text in
                    VoiceRig.holdToTalk.values.contains { text.contains($0) }
                }
            default: return []
            }
        }
    }

    static let holdToTalk = ["zh": "按住 fn 说话", "en": "Hold fn to talk"]
}

final class ShapeMarkEngine: PinyinEngine {
    let base = FakeEngine()

    init() {
        base.dictionary = ["yu": ["与", "于", "鱼"], "yu`": ["与", "于", "鱼"]]
    }

    func processKey(_ keycode: Int32, mask: Int32) -> Bool {
        guard keycode == 0x60, mask == 0, !base.input.isEmpty else { return base.processKey(keycode, mask: mask) }
        base.input.append("`")
        return true
    }

    func takeCommit() -> String? { base.takeCommit() }
    func snapshot() -> EngineSnapshot { base.snapshot() }
    func selectCandidate(onPage index: Int) -> Bool { base.selectCandidate(onPage: index) }
    func commitComposition() -> String? { base.commitComposition() }
    var rawInput: String { base.rawInput }
    func clearComposition() { base.clearComposition() }
    func setAsciiMode(_ on: Bool) { base.setAsciiMode(on) }
    func selectSchema(_ id: String) -> Bool { true }
}

extension VoiceRig {
    struct Pair: Sendable, CustomStringConvertible {
        var controlFirst = false
        var side = Key.Side.left
        var controlUpFirst = false

        static let all: [Pair] = [false, true].flatMap { controlFirst in
            [Key.Side.left, .right].flatMap { side in
                [false, true].map { Pair(controlFirst: controlFirst, side: side, controlUpFirst: $0) }
            }
        }

        var description: String {
            (controlFirst ? "⌃ then fn" : "fn then ⌃") + " (\(side) ⌃), " + (controlUpFirst ? "⌃ up first" : "fn up first")
        }
    }

    func pressPair(_ pair: Pair, apart: TimeInterval = 0.02) {
        if pair.controlFirst { press(pair.side, .control) } else { pressFn() }
        wait(apart)
        if pair.controlFirst { pressFn() } else { press(pair.side, .control) }
    }

    func releaseFirst(_ pair: Pair) {
        if pair.controlUpFirst { release(pair.side, .control) } else { releaseFn() }
    }

    func releaseSecond(_ pair: Pair) {
        if pair.controlUpFirst { releaseFn() } else { release(pair.side, .control) }
    }

    func tapPair(_ pair: Pair = Pair(), holding seconds: TimeInterval = 0.15) {
        pressPair(pair)
        wait(seconds)
        releaseFirst(pair)
        wait(0.02)
        releaseSecond(pair)
    }

    func listenHandsFree(_ pair: Pair = Pair(), sourceLocation: SourceLocation = #_sourceLocation) throws -> Int {
        tapPair(pair)
        #expect(host.composer.listensHandsFree, "not hands-free: \(host.composer.voice)", sourceLocation: sourceLocation)
        return try #require(dictation, "no dictation started: \(host.platformActions)", sourceLocation: sourceLocation)
    }

    var starts: Int { host.platformActions.filter { if case .startVoice = $0 { true } else { false } }.count }
    var cancels: Int { host.platformActions.filter { if case .cancelVoice = $0 { true } else { false } }.count }

    func noticesAlone(since start: Int) -> [String] {
        host.outputs.dropFirst(start).compactMap { if case let .notice(text) = $0 { text } else { nil } }
    }

    func said(_ text: String, since start: Int) -> Bool {
        host.outputs.dropFirst(start).contains { output in
            switch output {
            case let .notice(notice): return notice.contains(text)
            case let .panel(model?): return VoicePanelMarkAcceptanceTests.strings(in: model).contains { $0.contains(text) }
            default: return false
            }
        }
    }

    func panels(since start: Int) -> [PanelModel] {
        host.outputs.dropFirst(start).compactMap { if case let .panel(model?) = $0 { model } else { nil } }
    }

    enum FnFact: String, CaseIterable, Sendable {
        case nothing, changeInputSource, emojiAndSymbols, dictation, systemDefault, other, none

        var value: FnKeyAction? {
            switch self {
            case .nothing: .nothing
            case .changeInputSource: .changeInputSource
            case .emojiAndSymbols: .emojiAndSymbols
            case .dictation: .dictation
            case .systemDefault: .systemDefault
            case .other: .other(7)
            case .none: nil
            }
        }
    }
}

extension VoiceRig {
    enum Recording: String, CaseIterable, Sendable {
        case handsFree, handsFreeStopped, holdReleased
    }

    func record(_ recording: Recording, heard: String = "hello world",
                sourceLocation: SourceLocation = #_sourceLocation) throws -> Int {
        let id = try recording == .holdReleased ? listen(sourceLocation: sourceLocation)
            : listenHandsFree(sourceLocation: sourceLocation)
        host.send(.voice(.text(heard, id: id)))
        switch recording {
        case .handsFree: break
        case .handsFreeStopped: tapPair()
        case .holdReleased:
            wait(0.5)
            releaseFn()
        }
        let stopped = recording != .handsFree
        #expect(host.composer.voice == (stopped ? .finishing(id: id, text: heard) : .listening(id: id, text: heard)),
                "\(recording): \(host.composer.voice)", sourceLocation: sourceLocation)
        return id
    }

    static let history = ["gamma", "beta", "alpha"]

    func keepClipboardHistory() {
        let now = Date(timeIntervalSince1970: 1_800_000_000)
        host.clipboardNow = now
        host.clipboardHistory = Self.history.enumerated().map { index, text in
            ClipboardHistoryItem(text: text, copiedAt: now.addingTimeInterval(-300 - Double(index) * 60))
        }
        host.clipboard = .text(Self.history[0])
        host.keepClipboardHistory()
    }

    func putIn(_ text: String, since start: Int) -> Int? {
        host.outputs.indices.dropFirst(start).first { index in
            switch host.outputs[index] {
            case let .commit(put), let .commitAfterKey(put), let .typeOut(put), let .replace(put, _): put.contains(text)
            default: false
            }
        }
    }

    func told(_ action: PlatformAction, since start: Int) -> Int? {
        host.outputs.indices.dropFirst(start).first { host.outputs[$0] == .platform(action) }
    }
}

extension VoiceRig {
    final class Clock {
        let rig: VoiceRig
        private var pending: [(id: TimerID, due: TimeInterval)] = []
        private var seen = 0

        init(_ rig: VoiceRig) {
            self.rig = rig
        }

        func advance(_ seconds: TimeInterval) {
            noteStarted()
            let end = rig.world.now + seconds
            while let next = pending.indices.filter({ pending[$0].due <= end })
                .min(by: { pending[$0].due < pending[$1].due }) {
                let timer = pending.remove(at: next)
                rig.world.now = max(rig.world.now, timer.due)
                rig.host.send(.timer(timer.id))
                noteStarted()
            }
            rig.world.now = end
        }

        func takePending() -> [TimerID] {
            noteStarted()
            defer { pending = [] }
            return pending.map(\.id)
        }

        private func noteStarted() {
            for output in rig.host.outputs.dropFirst(seen) {
                if case let .startTimer(id, seconds) = output { pending.append((id, rig.world.now + seconds)) }
            }
            seen = rig.host.outputs.count
        }

        func tapPair() {
            rig.pressFn()
            advance(1 / 16)
            rig.press(.left, .control)
            advance(1 / 8)
            rig.releaseFn()
            rig.release(.left, .control)
        }

        func listenHandsFree(heard: String = "", sourceLocation: SourceLocation = #_sourceLocation) throws -> Int {
            let before = rig.starts
            tapPair()
            #expect(rig.host.composer.listensHandsFree, "not hands-free: \(rig.host.composer.voice)",
                    sourceLocation: sourceLocation)
            #expect(rig.starts == before + 1, "\(rig.host.platformActions)", sourceLocation: sourceLocation)
            let id = try #require(rig.dictation, "no dictation started: \(rig.host.platformActions)",
                                  sourceLocation: sourceLocation)
            if !heard.isEmpty { rig.host.send(.voice(.text(heard, id: id))) }
            return id
        }

        func listen(sourceLocation: SourceLocation = #_sourceLocation) throws -> Int {
            let before = rig.starts
            rig.pressFn()
            advance(1)
            #expect(rig.starts == before + 1 && !rig.host.composer.listensHandsFree, "\(rig.host.platformActions)",
                    sourceLocation: sourceLocation)
            return try #require(rig.dictation, "no dictation started: \(rig.host.platformActions)",
                                sourceLocation: sourceLocation)
        }
    }
}

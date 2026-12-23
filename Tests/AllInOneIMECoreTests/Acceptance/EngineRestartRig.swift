import Foundation
import Testing
@testable import AllInOneIMECore
import AllInOneIMETestSupport

enum EngineRestart: String, CaseIterable, Sendable {
    case atOnce, awayForAWhile, awayForSomeKeys, droppedByTheApp

    static let withoutKeys: [EngineRestart] = [.atOnce, .awayForAWhile, .droppedByTheApp]
}

enum NotAKey: String, CaseIterable, Sendable {
    case click, commit, cancel, leaveAndEnter

    func happen(in field: FakeHost, _ rig: EngineRestartRig) {
        switch self {
        case .click: field.send(.pointerDown)
        case .commit: field.send(.commit)
        case .cancel: field.send(.cancel)
        case .leaveAndEnter: rig.enterAgain(field)
        }
    }
}

final class PinyinServiceStandIn: @unchecked Sendable {
    final class Engine: PinyinEngine {
        private let base = FakeEngine()
        private let runs: () -> Bool
        private var schema = PinyinScheme.full.schema
        private var typesLetters = false

        init(runs: @escaping () -> Bool) { self.runs = runs }

        var isValid: Bool { runs() }
        var rawInput: String { runs() ? base.rawInput : "" }

        func processKey(_ keycode: Int32, mask: Int32) -> Bool { runs() && base.processKey(keycode, mask: mask) }
        func takeCommit() -> String? { runs() ? base.takeCommit() : nil }
        func selectCandidate(onPage index: Int) -> Bool { runs() && base.selectCandidate(onPage: index) }
        func deleteCandidate(onPage index: Int) -> Bool { runs() && base.deleteCandidate(onPage: index) }
        func commitComposition() -> String? { runs() ? base.commitComposition() : nil }
        func clearComposition() { if runs() { base.clearComposition() } }

        func snapshot() -> EngineSnapshot {
            guard runs() else { return EngineSnapshot(isAsciiMode: typesLetters) }
            let now = base.snapshot()
            typesLetters = now.isAsciiMode
            return now
        }

        func setAsciiMode(_ on: Bool) {
            typesLetters = on
            if runs() { base.setAsciiMode(on) }
        }

        func selectSchema(_ id: String) -> Bool {
            guard runs() else { return false }
            if schema != id { base.setAsciiMode(false) }
            schema = id
            return true
        }
    }

    private var run = 1
    private var isReady = true

    func serve(_ services: inout SessionServices) {
        services.levelOne = { [self] in isReady ? .engine(engine()) : .starting }
        services.engineIsValid = { ($0 as? Engine)?.isValid ?? true }
    }

    private func engine() -> Engine {
        let made = run
        return Engine { [self] in isReady && run == made }
    }

    func stop() { (run, isReady) = (run + 1, false) }

    func start() { isReady = true }

    func restart(_ how: EngineRestart, in field: FakeHost, meanwhile: () -> Void = {}) {
        if how == .droppedByTheApp { field.session.dropEngine() }
        stop()
        switch how {
        case .atOnce: break
        case .awayForAWhile, .droppedByTheApp: _ = field.session.ensureEngine()
        case .awayForSomeKeys: EngineRestartRig.type("ab ", in: field)
        }
        meanwhile()
        start()
    }
}

final class EngineRestartRig {
    final class World: @unchecked Sendable {
        var config: Config
        var now: TimeInterval = 100
        var dictionary: EnglishDictionary?
        init(_ config: Config) { self.config = config }
    }

    static let app = "com.example.chat"
    static let all: [Language] = [.english, .chinese, .french, .korean, .hindi]

    let world: World
    let pinyin = PinyinServiceStandIn()
    private let services: SessionServices

    var learned: LearnedStore { services.learned }

    init(start: Language, languages: [Language] = [.english, .chinese], englishWords: [String]? = nil) {
        var config = Config.default
        config.uiLanguage = "en"
        config.inputLanguages = languages
        config.defaultInput = start
        let world = World(config)
        self.world = world
        var services = SessionServices(loadSettings: { world.config })
        services.usableLanguages = { $0 }
        services.hangulTables = { PackData.hangul }
        services.hindiTables = { PackData.hindi }
        services.pointerUsedWithin = { _ in false }
        services.uptime = { world.now }
        services.weekStats = WeekStats(salt: Data(repeating: 0x5A, count: 32))
        world.dictionary = englishWords.map { EnglishDictionary($0) }
        services.englishDictionary = { world.dictionary }
        pinyin.serve(&services)
        self.services = services
    }

    func field(app: String = EngineRestartRig.app) -> FakeHost {
        let field = FakeHost(services: services)
        field.app = app
        field.appTypesKeys = true
        enter(field)
        return field
    }

    func enter(_ field: FakeHost) {
        field.focus()
        let asked = field.outputs.compactMap { if case let .readPasswordField(focus) = $0 { focus } else { nil } }
        if let focus = asked.last { field.send(.passwordField(false, focus: focus)) }
    }

    func enterAgain(_ field: FakeHost) {
        field.send(.blur)
        enter(field)
    }

    func restart(_ how: EngineRestart = .atOnce, in field: FakeHost, meanwhile: () -> Void = {}) {
        pinyin.restart(how, in: field, meanwhile: meanwhile)
    }

    func tapShift(in field: FakeHost) { tap(.modifier(.shift, .left), [.shift, .leftShift], in: field) }

    func tapCommand(in field: FakeHost) { tap(.modifier(.command, .left), [.command, .leftCommand], in: field) }

    private func tap(_ key: Key, _ modifiers: Modifiers, in field: FakeHost) {
        field.modifiers(ModifierChange(key: key, modifiers: modifiers, timestamp: world.now))
        world.now += 0.1
        field.modifiers(ModifierChange(key: key, modifiers: [], timestamp: world.now))
        world.now += 0.5
    }

    func choose(_ language: Language, in field: FakeHost, at location: SourceLocation = #_sourceLocation) {
        for _ in world.config.inputLanguages where field.composer.input != .language(language) { tapShift(in: field) }
        #expect(field.composer.input == .language(language), "taps of Shift lead to \(language)", sourceLocation: location)
    }

    func tellConversation(_ messages: String, in field: FakeHost) {
        guard let asked = field.conversationReads.last else { return }
        let read = ConversationRead(title: "Team", before: "", messages: messages, titleIsSpecific: true)
        field.send(.conversation(read, focus: asked.focus))
    }

    static func codeField(start: Input, _ world: SuggestionsWorld = SuggestionsWorld()) throws -> (FakeHost, PinyinServiceStandIn) {
        let pinyin = PinyinServiceStandIn(), app = "com.example.editor"
        world.addCode("python", packs: [try SuggestionsCodingPacksTests.shipped("python")])
        world.config.changeProfile(for: app) { $0.startingInput = start }
        let field = world.field(app: app) { pinyin.serve(&$0) }
        for _ in world.config.inputs where field.host.composer.input != .code { field.tapShift() }
        try #require(field.host.composer.input == .code, "taps of Shift lead to Code")
        field.host.appTypesKeys = true
        return (field.host, pinyin)
    }

    @discardableResult
    static func type(_ text: String, in field: FakeHost) -> [Bool] {
        text.map { field.press(SuggestionKeys.key($0)) }
    }

    static func sample(_ language: Language) -> (keys: String, text: String) {
        switch language {
        case .chinese: ("nihao ", "你好")
        case .english, .french: ("nihao ", "nihao ")
        case .korean: ("gksrmf ", "한글 ")
        case .hindi: ("namaste ", "नमस्ते ")
        }
    }

    static func expect(_ language: Language, in field: FakeHost, _ comment: String = "",
                       at location: SourceLocation = #_sourceLocation) {
        let (keys, text) = sample(language)
        field.document = ""
        type(keys, in: field)
        #expect(field.document == text, "\(language) is typed \(comment)", sourceLocation: location)
        #expect(field.composer.input == .language(language), "\(comment)", sourceLocation: location)
    }
}

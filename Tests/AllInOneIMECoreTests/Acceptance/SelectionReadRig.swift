import AllInOneIMETestSupport
import Foundation
import Testing
@testable import AllInOneIMECore

struct SelectionReadRig {
    enum MagicKey: String, CaseIterable, Sendable {
        case at = "@"
        case tilde = "~"
        case combination = ""

        var event: KeyEvent {
            switch self {
            case .at: FakeHost.at
            case .tilde: KeyEvent(keyCode: 0, characters: "~")
            case .combination: MagicChordAcceptanceTests.chordKey
            }
        }
    }

    enum Told: CaseIterable, Sendable {
        case untold
        case empty
        case notEmpty
    }

    static let selected = "The board meets on Thursday."
    static let before = "Dear all,\n"
    static let after = "\nBest regards"
    static let keypadEnter = KeyEvent(keyCode: VirtualKey.keypadEnter, characters: "\u{3}")
    static let commandReturn = KeyEvent(keyCode: VirtualKey.returnKey, characters: "\r", modifiers: .command)
    static let repeatedReturn = KeyEvent(keyCode: VirtualKey.returnKey, characters: "\r", isRepeat: true)
    static let left = KeyEvent(keyCode: VirtualKey.left, characters: "\u{F702}")
    static let words = ["gaiduanyidian": ["改短一点", "改短一店"], "fanyi": ["翻译", "番以"]]

    let host: FakeHost
    let model: OneAtKeyAloneTests.Model
    let magicKey: MagicKey
    let told: Told
    let document: String
    let selection: Range<Int>?

    init(_ magicKey: MagicKey = .at, told: Told = .notEmpty, selected: Bool = true, chinese: Bool = false,
         language: String = "en", adjust: (inout SessionServices) -> Void = { _ in }) {
        var config = Config.default
        config.uiLanguage = language
        config.provider = .apple
        config.claudeInBackground = false
        config.setOrder([Language.chinese, .english])
        config.setOrder([OutputLanguage.english, .chinese])
        if magicKey == .combination {
            config.magicChord = GearKeepsTextAcceptanceTests.chord
        } else {
            config.commandTrigger = magicKey.rawValue
        }
        let (fixed, model, engine) = (config, OneAtKeyAloneTests.Model(), FakeEngine())
        engine.dictionary.merge(Self.words) { $1 }
        var services = SessionServices(converter: Converter(loadConfig: { fixed }, loadJargon: { _ in [] }, appleModel: model),
                                       loadSettings: { fixed })
        adjust(&services)
        services.levelOne = { .engine(engine) }
        services.programInstalled = { _ in true }
        let host = FakeHost(services: services)
        host.focus()
        host.composer.setInputMode(chinese ? .chinese : .english)
        let start = (Self.before as NSString).length
        host.document = Self.before + (selected ? Self.selected : "") + Self.after
        host.caretOffset = start
        host.selection = selected ? start..<start + (Self.selected as NSString).length : nil
        host.selectionReadsWait = true
        (self.host, self.model, self.magicKey, self.told) = (host, model, magicKey, told)
        (document, selection) = (host.document, host.selection)
        host.press(magicKey.event, with: context(follows: true))
        #expect(composer.oneAt != nil && composer.selectionPending && host.selectionReads.count == 1, "the premise: a read goes on")
    }

    var composer: Composer { host.composer }
    var requests: [AppleModelRequest] { model.requests }

    func context(follows: Bool = false) -> FieldContext {
        var context = host.context
        context.selection = nil
        context.selectionFollows = follows
        context.beforeCaret = .unknown
        switch told {
        case .untold: context.selectedRange = nil
        case .empty: context.selectedRange = host.caret..<host.caret
        case .notEmpty: break
        }
        return context
    }

    @discardableResult
    func press(_ key: KeyEvent) -> Bool { host.press(key, with: context()) }

    func type(_ text: String) {
        for character in text { press(character == " " ? FakeHost.space : k(String(character))) }
    }

    func tapOption() { tap(.modifier(.option, .left), [.option, .leftOption]) }
    func tapShift() { tap(.modifier(.shift, .left), [.shift, .leftShift]) }

    private func tap(_ key: Key, _ down: KeyModifiers) {
        host.modifiers(ModifierChange(key: key, modifiers: down, timestamp: 100))
        host.modifiers(ModifierChange(key: key, modifiers: [], timestamp: 100.1))
    }

    func quiet(_ seconds: TimeInterval = 0.15) { host.settle(timeout: seconds) { false } }

    func quietOnceAnswered(_ seconds: TimeInterval) {
        host.settle { !composer.isLevelTwo || composer.phase == .choosing }
        quiet(seconds)
    }

    func holding(_ typed: String) -> String { Self.before + magicKey.rawValue + typed + Self.after }

    func texts(_ request: AppleModelRequest) -> String { YourNameAcceptanceTests.texts(request).joined(separator: "\n") }

    func saysReading(_ words: String = "Reading the selection…") -> Bool { host.panel?.detail?.contains(words) == true }

    var shown: String {
        "draft \(composer.draft), document \(host.document), rows \(host.panel?.rows.map(\.text) ?? []), detail \(host.panel?.detail ?? "nil")"
    }

    var state: [String] {
        [host.document, host.marked, composer.draft, String(describing: host.selection), String(composer.isComposing),
         String(composer.isLevelTwo), composer.draftCommand?.name ?? "-", composer.activeCommand?.name ?? "-",
         String(composer.selectionPending), "\(host.settingsOpened.count) settings", host.comparablePanel?.detail ?? "-",
         host.noticeAlone ?? "-"] + requests.map(texts)
    }

    func expectNothingDone(_ note: String, sourceLocation: SourceLocation = #_sourceLocation) {
        #expect(host.document == document && host.selection == selection, "\(note): \(shown)", sourceLocation: sourceLocation)
        #expect(requests.isEmpty && !composer.isLevelTwo, "\(note): \(requests.map(\.prompt))", sourceLocation: sourceLocation)
        #expect(host.settingsOpened.isEmpty && host.opened.isEmpty && host.platformActions.isEmpty, "\(note)", sourceLocation: sourceLocation)
    }

    func expectStillReading(_ note: String, sourceLocation: SourceLocation = #_sourceLocation) {
        quiet(0.05)
        #expect(composer.selectionPending, "\(note): the read was ended: \(shown)", sourceLocation: sourceLocation)
        expectNothingDone(note, sourceLocation: sourceLocation)
    }

    func expectAskedOnce(aboutSelection: Bool, holding words: [String] = [], _ note: String,
                         sourceLocation: SourceLocation = #_sourceLocation) {
        host.settle(timeout: 5) { !requests.isEmpty }
        quiet()
        #expect(requests.count == 1, "\(note): \(requests.count) requests; \(shown)", sourceLocation: sourceLocation)
        let sent = requests.first.map(texts) ?? ""
        #expect(sent.contains(Self.selected) == aboutSelection, "\(note): \(sent)", sourceLocation: sourceLocation)
        for word in words { #expect(sent.contains(word), "\(note): no \(word) in \(sent)", sourceLocation: sourceLocation) }
        #expect(host.document == document, "\(note): \(host.document)", sourceLocation: sourceLocation)
        #expect(host.settingsOpened.isEmpty, "\(note)", sourceLocation: sourceLocation)
    }

    func expectLeft(document expected: String, _ note: String, sourceLocation: SourceLocation = #_sourceLocation) {
        func check(_ when: String) {
            #expect(host.document == expected, "\(note), \(when): \(host.document)", sourceLocation: sourceLocation)
            if expected == document { #expect(host.selection == selection, "\(note), \(when)", sourceLocation: sourceLocation) }
            #expect(!composer.isComposing && composer.draft.isEmpty && !composer.selectionPending, "\(note), \(when): \(shown)",
                    sourceLocation: sourceLocation)
            #expect(requests.isEmpty && host.settingsOpened.isEmpty, "\(note), \(when)", sourceLocation: sourceLocation)
        }
        check("at once")
        host.answerFieldReads()
        quiet(0.05)
        check("after the late answer")
    }
}

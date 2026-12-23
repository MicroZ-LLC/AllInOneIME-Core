import AllInOneIMETestSupport
import Foundation
import Testing
@testable import AllInOneIMECore

struct TeamsAtDeletedTextRig {
    typealias Magic = TeamsAt.Magic
    typealias Backspace = TeamsAt.Backspace
    typealias Typist = TeamsAt.Typist
    typealias Caret = TeamsAtAccessibilityCaretTests

    enum MagicKey: CaseIterable, Sendable {
        case character, combination
    }

    enum Answer: CaseIterable, Sendable {
        case came, waits, cameAtTheFocus
    }

    static let commandA = ComposerOrder.commandA
    static let shiftLeft = KeyEvent(keyCode: VirtualKey.left, characters: "\u{F702}", modifiers: .shift)

    let typist: Typist
    let accessibility: Caret.Spy
    let model = OneAtKeyAloneTests.Model()
    let magicKey: MagicKey

    init(_ field: Magic.Field, _ magicKey: MagicKey, trigger: String = "@", input: Language = .english, goesOnTelling: Bool = true,
         there: String = "", actionKey: ActionKey = .enter) throws {
        typist = Typist(field, .stale, trigger: trigger, input: input)
        self.magicKey = magicKey
        let (host, world, model) = (typist.host, typist.rig.world, model)
        if goesOnTelling { TeamsAt.markStale(typist) }
        accessibility = Caret.accessibility(nil, in: typist)
        host.session.services.converter = Converter(loadConfig: { world.config }, loadJargon: { _ in [] }, appleModel: model)
        world.config.provider = .apple
        world.config.actionKey = actionKey
        if magicKey == .combination { world.config.magicChord = MagicChordAcceptanceTests.chord }
        host.send(.configChanged)
        host.document = there
        host.send(.passwordField(false, focus: host.session.fieldSession))
        try Magic.check(typist.rig, types: input)
    }

    var host: FakeHost { typist.host }
    var composer: Composer { host.composer }
    var selected: String? { composer.selection?.text }
    var texts: [[String]] { model.requests.map(YourNameAcceptanceTests.texts) }

    func press(_ key: KeyEvent) { typist.rig.press(key) }

    func type(_ text: String) { typist.rig.type(text) }

    func pressMagicKey() {
        switch magicKey {
        case .character: typist.magicKey()
        case .combination: press(MagicChordAcceptanceTests.chordKey)
        }
    }

    func selectAll() {
        accessibility.answer = nil
        press(Self.commandA)
        host.selection = 0..<host.document.utf16.count
    }

    func deleteAll(_ answer: Answer) {
        host.fieldReadsWait = answer != .came
        accessibility.answer = 0
        press(Backspace.backspace)
        guard answer == .cameAtTheFocus else { return }
        host.send(.blur)
        host.fieldReadsWait = false
        TeamsAt.takeFocus(typist)
    }

    func emptiedByCommandA(_ answer: Answer = .came) throws {
        type("abc")
        selectAll()
        deleteAll(answer)
        try #require(host.document == "abc" && host.selection == 0..<3, "the premise, the app goes on telling abc: \(typist.state)")
    }

    func emptiedByThreeBackspaces() throws {
        type("abc")
        accessibility.answer = 0
        for _ in 0..<3 { press(Backspace.backspace) }
        try #require(host.document == "abc" && host.selection == nil, "the premise, the app goes on telling abc: \(typist.state)")
    }

    func ask(_ request: String) -> [String] {
        type(request)
        press(FakeHost.enter)
        return firstRequest()
    }

    func firstRequest() -> [String] {
        host.settle(timeout: 10) { !model.requests.isEmpty }
        return texts.first ?? []
    }
}

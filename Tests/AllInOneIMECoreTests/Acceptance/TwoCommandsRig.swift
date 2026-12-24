import AllInOneIMETestSupport
import Foundation
import Testing
@testable import AllInOneIMECore

struct TwoCommands: Sendable, CustomTestStringConvertible {
    enum Names: CaseIterable, Sendable {
        case standard, own, alike

        var overrides: [String: PresetOverride] {
            switch self {
            case .standard: [:]
            case .own: ["improve": PresetOverride(name: "polish"), "translate": PresetOverride(name: "fanyi")]
            case .alike: ["improve": PresetOverride(name: "fix"), "translate": PresetOverride(name: "fixed")]
            }
        }
    }

    static let all: [TwoCommands] = ["@", "~"].flatMap { trigger in
        [PresetCommand.translate, .improve].flatMap { first in
            Names.allCases.map { TwoCommands(trigger: trigger, leads: first, names: $0) }
        }
    }
    static let improveTranslate = TwoCommands(trigger: "@", leads: .improve, names: .standard)
    static let some = [
        TwoCommands(trigger: "@", leads: .translate, names: .standard), improveTranslate,
        TwoCommands(trigger: "~", leads: .translate, names: .own), TwoCommands(trigger: "~", leads: .improve, names: .alike),
    ]

    let trigger: String
    let leads: PresetCommand
    let names: Names

    var first: String { name(leads) }
    var second: String { name(leads.other) }
    var opening: String { trigger + first + " " }
    var alsoSecond: String { trigger + second }
    var written: String { opening + alsoSecond }
    var testDescription: String { written }

    func name(_ preset: PresetCommand) -> String { names.overrides[preset.rawValue]?.name ?? preset.defaultName }
}

struct TwoCommandsRig {
    struct State: Equatable {
        let draft: String
        let panel: PanelModel?
        let document: String
        let selection: Range<Int>?
        let phase: Composer.Phase
        let requests: Int
        let notice: String?
    }

    static let text = "see you at the station"
    static let selected = "The board meets on Thursday."
    static let around = (before: "Dear all,\n", after: "\nBest regards")
    static let documentWithSelection = around.before + selected + around.after
    static let versions = ["Meet me at the station.", "I will see you there.", "Until then, at the station."]
    static let snippet = CustomCommand(name: "sig", type: .snippet, text: "Best regards")

    let pair: TwoCommands
    let rig: KRRig

    init(_ pair: TwoCommands, selecting: Bool = false, used: [String] = [], adjust: (inout Config) -> Void = { _ in }) {
        let world = KRWorld(language: "en")
        world.config.outputLanguages = [.chinese, .english]
        world.config.commandTrigger = pair.trigger
        world.config.presetCommands = pair.names.overrides
        world.config.customCommands = [Self.snippet]
        adjust(&world.config)
        for name in used { world.usage.record(name, in: "com.example.editor") }
        (self.pair, rig) = (pair, KRRig(world))
        if selecting { select() }
    }

    static func byChord(_ pair: TwoCommands, selecting: Bool = false) -> TwoCommandsRig {
        TwoCommandsRig(pair, selecting: selecting) { $0.magicChord = KRRig.chord }
    }

    static func key(_ character: Character) -> KeyEvent {
        switch character {
        case "@": FakeHost.at
        case "~": KRRig.tilde
        case " ": FakeHost.space
        default: k(String(character))
        }
    }

    static func times(_ part: String, in whole: String) -> Int { whole.components(separatedBy: part).count - 1 }

    var host: FakeHost { rig.host }
    var composer: Composer { rig.host.composer }
    var rows: [PanelModel.Row] { host.panel?.rows ?? [] }
    var listed: [String] { rows.map(\.text) }
    var opensByChord: Bool { rig.world.config.magicChord != nil }

    var state: State {
        State(draft: composer.draft, panel: host.comparablePanel, document: host.document,
              selection: host.selection, phase: composer.phase, requests: rig.requests, notice: host.noticeAlone)
    }

    var hint: String? { if case let .hint(text)? = host.panel?.status { text } else { nil } }

    func select(_ text: String = TwoCommandsRig.selected) {
        let start = Self.around.before.utf16.count
        host.document = Self.around.before + text + Self.around.after
        host.selection = start..<start + text.utf16.count
    }

    func type(_ text: String) { for character in text { host.press(Self.key(character)) } }

    func open(_ request: String) {
        host.press(opensByChord ? KRRig.chordKey : Self.key(Character(pair.trigger)))
        host.fieldTold(KRRig.element)
        type(String(request.dropFirst()))
    }

    func act(answering versions: [String] = TwoCommandsRig.versions) throws {
        rig.answers(versions)
        host.press(FakeHost.enter)
        try rig.finish()
        host.settle(timeout: 0.05) { false }
    }

    func settleRequest() {
        host.settle { if case .translating = composer.phase { false } else { true } }
    }

    func ask(_ request: String, answering versions: [String] = TwoCommandsRig.versions) throws {
        open(request)
        try act(answering: versions)
    }

    func reopenKept(in document: String = "") throws {
        rig.leaveAndComeBack()
        (host.document, host.selection) = (document, nil)
        open(pair.trigger)
        try rig.reopen()
        try rig.finish()
    }
}

extension TwoCommandsRig {
    var you: [String] {
        rows.filter { if case .question? = $0.chatLine { true } else { false } }.map(\.said)
    }
    var original: PanelModel.Row? { rows.first { $0.comment == "Original" } }

    func expectShown(_ text: String, numbered: Bool = true, _ note: String = "", sourceLocation: SourceLocation = #_sourceLocation) {
        #expect(you == [text], "\(note) You: \(you)", sourceLocation: sourceLocation)
        #expect(original?.text == text, "\(note) Original: \(listed)", sourceLocation: sourceLocation)
        #expect(original?.label == (numbered ? "0" : ""), "\(note) the original's number: \(rows.map(\.label))", sourceLocation: sourceLocation)
    }

    func sent(_ index: Int = 0) throws -> RASent {
        let bodies = RAStubProtocol.bodies(rig.world.server)
        return try RASent(try #require(bodies.indices.contains(index) ? bodies[index] : nil, "request \(index + 1) of \(bodies.count)"))
    }

    func expectOnlyRequest(about text: String, sourceLocation: SourceLocation = #_sourceLocation) throws {
        #expect(rig.requests == 1, "\(rig.requests) requests", sourceLocation: sourceLocation)
        let sent = try sent()
        #expect(sent.lastUser == text, "\(sent.messages)", sourceLocation: sourceLocation)
        expectBoth(sent, about: text, sourceLocation: sourceLocation)
    }

    func expectBoth(_ sent: RASent, about text: String, sourceLocation: SourceLocation = #_sourceLocation) {
        let times = ([sent.system] + sent.messages.map(\.text)).map { Self.times(text, in: $0) }.reduce(0, +)
        #expect(times == 1, "\(text) is \(times) times in \(sent.messages), system: \(sent.system)", sourceLocation: sourceLocation)
        for name in [pair.first, pair.second].map({ pair.trigger + $0 }) {
            #expect(!sent.messages.contains { $0.text.contains(name) }, "\(name): \(sent.messages)", sourceLocation: sourceLocation)
        }
        for preset in PresetCommand.allCases {
            #expect(sent.system.contains(preset.defaultPrompt(language: "en")), "\(preset): \(sent.system)", sourceLocation: sourceLocation)
        }
    }

    func expectOnlyTheFirst(_ sent: RASent, about text: String, sourceLocation: SourceLocation = #_sourceLocation) {
        #expect(sent.lastUser == text, "\(sent.messages)", sourceLocation: sourceLocation)
        #expect(sent.system.contains(pair.leads.defaultPrompt(language: "en")), "\(sent.system)", sourceLocation: sourceLocation)
        #expect(!sent.system.contains(pair.leads.other.defaultPrompt(language: "en")), "\(sent.system)", sourceLocation: sourceLocation)
    }
}

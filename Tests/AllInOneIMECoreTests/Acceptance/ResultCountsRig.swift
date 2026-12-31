import Foundation
import Testing
@testable import AllInOneIMECore
import AllInOneIMETestSupport

final class RCDefaults: KeyValueStore {
    private let values = MemoryKeyValueStore()
    private let log = Locked<[String]>(initialState: [])

    var written: [String] { log.withLock { $0 } }

    func turn(_ on: Bool) { values.set(on, forKey: ResultCountStore.switchKey) }

    func data(forKey key: String) -> Data? { values.data(forKey: key) }
    func string(forKey key: String) -> String? { values.string(forKey: key) }
    func bool(forKey key: String) -> Bool { values.bool(forKey: key) }

    func set(_ data: Data, forKey key: String) { noted(key).set(data, forKey: key) }
    func set(_ string: String, forKey key: String) { noted(key).set(string, forKey: key) }
    func set(_ bool: Bool, forKey key: String) { noted(key).set(bool, forKey: key) }
    func removeValue(forKey key: String) { noted(key).removeValue(forKey: key) }

    private func noted(_ key: String) -> MemoryKeyValueStore {
        log.withLock { $0.append(key) }
        return values
    }
}

struct RCTally: Equatable {
    var inserted = 0, takenBack = 0
}

enum RCKind: String, CaseIterable, Sendable {
    case improve, reply

    var own: String { self == .improve ? KRRig.original : "say yes" }
    var versions: [String] { self == .improve ? KRRig.versions : RCField.replies }
}

enum RCPick: String, CaseIterable, Sendable { case key, click }

struct RCField {
    static let app = "com.example.editor"
    static let otherApp = "com.example.other"
    static let noAIApp = "com.example.bank"
    static let undo = KeyEvent(keyCode: 0x06, characters: "z", charactersIgnoringModifiers: "z", modifiers: .command)
    static let redo = KeyEvent(keyCode: 0x06, characters: "z", charactersIgnoringModifiers: "z", modifiers: [.command, .shift])
    static let controlZ = KeyEvent(keyCode: 0x06, characters: "\u{1A}", charactersIgnoringModifiers: "z", modifiers: .control)
    static let copy = KeyEvent(keyCode: 0x08, characters: "c", charactersIgnoringModifiers: "c", modifiers: .command)
    static let zero = KeyEvent(keyCode: 0, characters: "0")
    static let one = KeyEvent(keyCode: 0, characters: "1")
    static let letter = KeyEvent(keyCode: 0, characters: "a")
    static let shiftEnter = KeyEvent(keyCode: VirtualKey.returnKey, characters: "\r", modifiers: .shift)
    static let shiftDown = ModifierChange(key: .modifier(.shift, .left), modifiers: [.shift, .leftShift], timestamp: 1)
    static let replies = ["Sure, see you.", "Yes, that works."]
    static let selected = "this sentence have a error"
    static let corrected = "This sentence contains an error."

    let world: KRWorld
    let defaults: RCDefaults
    let store: ResultCountStore
    let rig: KRRig

    init(on: Bool?, defaults: RCDefaults = RCDefaults()) {
        world = KRWorld(language: "en")
        world.config.customCommands = [CustomCommand(name: "tidy", type: .prompt, prompt: "Straighten this: {input}"),
                                       CustomCommand(name: "shout", type: .run, argv: ["/bin/echo"])]
        world.config.appProfiles[Self.noAIApp] = AppProfile(noAI: true)
        self.defaults = defaults
        if let on { defaults.turn(on) }
        store = ResultCountStore(defaults: defaults)
        rig = KRRig(world, app: Self.app)
        rig.session.services.resultCounts = store
    }

    static func inEnglish(on: Bool? = true, _ body: (RCField) throws -> Void) async throws {
        try await withInterfaceLanguage("en") { try body(RCField(on: on)) }
    }

    var host: FakeHost { rig.host }
    var focus: Int { rig.session.fieldSession }
    var names: Set<String> { Set(store.counts.commands.keys) }
    var nothingStored: Bool { names.isEmpty && defaults.written.isEmpty }
    var onScreen: Bool { host.composer.phase == .choosing }

    func tally(_ name: String = "improve") -> RCTally { Self.tally(name, in: store) }

    static func tally(_ name: String = "improve", in store: ResultCountStore) -> RCTally {
        guard let count = store.counts.commands[name] else { return RCTally() }
        return RCTally(inserted: count.inserted, takenBack: count.takenBack)
    }

    func context(ofApp app: String?) -> FieldContext {
        var context = host.context
        context.field = FieldInfo(app: app)
        return context
    }

    func leave(to app: String?) {
        host.send(.blur)
        host.app = app
        host.focus()
    }

    func focusOrdinaryFieldWithNoBlur() {
        (world.secure, host.passwordField) = (false, false)
        host.send(.focus(FieldInfo(app: Self.app)))
        host.send(.passwordField(false, focus: focus))
    }

    func ask(_ kind: RCKind) throws {
        switch kind {
        case .improve: try rig.ask()
        case .reply: try askReply()
        }
    }

    func askReply(_ replies: [String] = RCField.replies) throws {
        rig.replies(replies)
        rig.start("@reply say yes", ticket: KRRig.element)
        try rig.finish()
    }

    func rewriteSelection() throws {
        host.document = Self.selected
        host.selection = 0..<Self.selected.utf16.count
        rig.answers([Self.corrected])
        rig.start("@improve more formal", ticket: KRRig.element)
        try rig.finish()
    }

    func click(_ matches: (PanelModel.Row) -> Bool) throws {
        let row = host.panel?.rows.firstIndex { $0.pickable && matches($0) }
        host.send(.pick(try #require(row, "the premise: a row to click: \(rig.texts)")))
    }

    func pick(_ way: RCPick, of kind: RCKind) throws {
        switch way {
        case .key: host.press(Self.one, with: context(ofApp: Self.app))
        case .click: try click { $0.label == "1" }
        }
        try #require(host.document == kind.versions[0], "the premise: version 1 went in: \(host.document)")
    }

    func insert(_ kind: RCKind = .improve, ticket: FieldTicket? = KRRig.element) throws {
        host.document = ""
        rig.leaveAndComeBack()
        if kind == .improve { try rig.ask(ticket: ticket) } else { try askReply() }
        host.press(Self.one)
        try #require(host.document == kind.versions[0], "the premise: version 1 went in: \(host.document)")
    }

    func select(_ count: Int?, _ matches: (PanelModel.Row) -> Bool) throws -> String {
        let rows = host.panel?.rows ?? [], found = rows.firstIndex(where: matches)
        let row = try #require(found, "the premise: a row to select in: \(rig.texts)")
        let range = 0..<(count ?? rows[row].text.count), selected = rows[row].copiedText(range)
        let text = try #require(selected, "the premise: \(range) can be selected")
        host.send(.selectText(ChatTextSelection(row: row, range: range, text: text)))
        try #require(host.composer.chatSelected?.text == text, "the premise: it is selected")
        return text
    }

    func comeIn(for seconds: TimeInterval = 0.3) { _ = host.settle(timeout: seconds) { false } }
}

extension RCField {
    func askFurther(with key: KeyEvent = FakeHost.enter) {
        host.type("shorter")
        host.press(key)
    }

    func start(_ kind: RCKind, finished: Int) throws {
        switch kind {
        case .improve:
            rig.answers(KRRig.versions)
            rig.start("@improve see you at 3", ticket: KRRig.element)
        case .reply:
            rig.replies(Self.replies)
            rig.start("@reply say yes", ticket: KRRig.element)
        }
        try write(kind, finished: finished)
    }

    func write(_ kind: RCKind, finished: Int) throws {
        guard case let .translating(request) = host.composer.phase else {
            Issue.record("the premise: the answer is awaited: \(host.composer.phase)")
            return
        }
        let done = Array(kind.versions.prefix(finished))
        let versions = kind == .reply
            ? done.map { CandidateLine($0) } + [CandidateLine("Yes, th", isComplete: false)]
            : [CandidateLine("```drafts\n" + (done + ["Three o'cl"]).joined(separator: "\n---\n"), isComplete: false)]
        let update = ConversionUpdate(result: ConversionResult(versions: versions), rawText: versions.map(\.text).joined(separator: "\n"),
                                      isFinal: false, elapsed: 0, fromCache: false)
        host.send(.task(TaskID(slot: nil, serial: 0), .converted(update, request: request)))
        try #require(host.composer.phase == .translating(id: request) && host.panel != nil, "the premise: it is still being written")
    }

    func reopen(_ kind: RCKind) throws {
        rig.leaveAndComeBack()
        host.document = ""
        rig.openList()
        try rig.reopen()
        try #require(host.composer.showsReopenedResult, "the premise: it is open again")
    }
}

enum RCState: String, CaseIterable, Sendable {
    case firstRound, firstRoundPartlyWritten, finished, followUpTyped, textSelected, selectionRewritten
    case furtherRound, furtherRoundPartlyWritten, furtherRoundOfReply, furtherRoundFailed, reopened, reopenedAndFurtherRound

    static let pickable: Set<RCState> = [.firstRoundPartlyWritten, .finished, .followUpTyped, .selectionRewritten,
                                         .furtherRoundPartlyWritten, .furtherRoundFailed, .reopened]

    var pickKey: KeyEvent { self == .selectionRewritten || self == .furtherRoundOfReply ? RCField.one : RCField.shiftEnter }

    func reach(_ field: RCField) throws {
        switch self {
        case .firstRound, .firstRoundPartlyWritten: return try field.start(.improve, finished: self == .firstRound ? 0 : 1)
        case .selectionRewritten: return try field.rewriteSelection()
        case .furtherRoundOfReply:
            try field.askReply()
            field.rig.replies(RCField.replies)
            return field.askFurther(with: RCField.shiftEnter)
        default: try field.rig.ask()
        }
        if self == .reopened || self == .reopenedAndFurtherRound { try field.reopen(.improve) }
        switch self {
        case .followUpTyped: field.host.type("shorter")
        case .textSelected: _ = try field.select(6) { $0.label == "1" }
        case .furtherRoundFailed:
            RAStubProtocol.enqueue(field.world.server, .status(400))
            field.askFurther()
            try #require(field.host.settle { field.onScreen && field.host.composer.refineError != nil }, "the premise: it failed")
        case .furtherRound, .furtherRoundPartlyWritten, .reopenedAndFurtherRound:
            field.rig.answers(KRRig.versions)
            field.askFurther()
            if self == .furtherRoundPartlyWritten { try field.write(.improve, finished: 1) }
        default: break
        }
    }
}

import Foundation
import Testing
@testable import AllInOneIMECore
import AllInOneIMETestSupport

final class KRWorld: @unchecked Sendable {
    var now: TimeInterval = 1_000
    var secure = false
    var usage = CommandUsage()
    var usageSaves = 0
    var remembered = 0
    var scheduled: [(due: TimeInterval, work: @Sendable () -> Void)] = []
    var opened: [String] = []
    var reminders = 0
    var programs = 0
    var config: Config
    let server = "kept-result-\(UUID().uuidString.lowercased()).test"
    lazy var store = KeptResultStore(schedule: { [weak self] delay, work in
        guard let self else { return }
        scheduled.append((now + delay, work))
    })

    init(language: String) {
        config = .default
        config.uiLanguage = language
        config.setOrder([Language.chinese, .english])
        config.provider = .anthropic
        config.anthropic.baseURL = "https://\(server)"
        config.outputLanguages = [.english]
    }

    func runScheduled() {
        for _ in 0..<5 {
            let due = scheduled.filter { $0.due <= now }
            guard !due.isEmpty else { return }
            scheduled.removeAll { $0.due <= now }
            due.forEach { $0.work() }
        }
    }
}

struct KRRig {
    static let element = FieldTicket(element: 1)
    static let chord = KeyShortcut(keyCode: 0x31, modifiers: .option, name: "⌥Space")
    static let chordKey = KeyEvent(keyCode: 0x31, characters: "\u{00A0}", charactersIgnoringModifiers: " ", modifiers: .option)
    static let delete = KeyEvent(keyCode: VirtualKey.delete, characters: "\u{7F}")
    static let optionTwo = KeyEvent(keyCode: 0x13, characters: "™", charactersIgnoringModifiers: "2", modifiers: .option)
    static let versions = ["Let us meet at three.", "Three o'clock works for me.", "At three, then."]
    static let original = "see you at 3"
    static let tilde = KeyEvent(keyCode: 0x32, characters: "~", charactersIgnoringModifiers: "~", modifiers: .shift)

    let world: KRWorld
    let host: FakeHost

    init(_ world: KRWorld, app: String = "com.example.editor") {
        self.world = world
        let converter = Converter(client: BedrockClient(session: RAStubProtocol.session()), loadConfig: { world.config },
                                  loadKey: { provider, _ in provider == .anthropic ? "sk-test" : nil }, loadJargon: { _ in [] })
        var services = SessionServices(converter: converter, loadSettings: { world.config })
        services.levelOne = { .engine(FakeEngine()) }
        services.uptime = { world.now }
        services.secureInputActive = { world.secure }
        services.loadCommandUsage = { world.usage }
        services.saveCommandUsage = { world.usage = $0; world.usageSaves += 1 }
        services.recordQuestion = { _ in world.remembered += 1 }
        services.parseReminder = { ReminderDraft(title: $0) }
        services.addReminder = { _ in world.reminders += 1 }
        services.runProgram = { _, _ in
            world.programs += 1
            return AsyncThrowingStream { stream in
                stream.yield(ConversionUpdate(result: ConversionResult(versions: [CandidateLine("program output")]), rawText: "program output", isFinal: true,
                                              elapsed: 0, fromCache: false))
                stream.finish()
            }
        }
        services.searchFiles = { _, _ in [SearchResult(name: "Notes", path: "/tmp/Notes.app")] }
        services.keptResults = world.store
        host = FakeHost(services: services)
        host.app = app
        host.focus()
        host.composer.setInputMode(.english)
    }

    var session: InputSession { host.session }
    var store: KeptResultStore { world.store }
    var requests: Int { RAStubProtocol.bodies(world.server).count }
    var texts: [String] { host.panel?.rows.map(\.text) ?? [] }
    var resultRow: PanelModel.Row? { host.panel?.rows.first { $0.text.hasPrefix("Last ") || $0.text.hasPrefix("刚才的 ") } }

    func answers(_ versions: [String]) {
        RAStubProtocol.enqueue(world.server, .answer(versions.count == 1 ? versions[0] : AIDrafts.block(versions)))
    }

    func replies(_ texts: [String]) {
        RAStubProtocol.enqueue(world.server, .answer(texts.map { "<reply>\($0)</reply>" }.joined(separator: "\n")))
    }

    func start(_ command: String, ticket: FieldTicket?) {
        if world.config.magicChord != nil {
            host.press(Self.chordKey)
        } else if command.hasPrefix("~") {
            host.press(Self.tilde)
        } else {
            host.type(String(command.prefix(1)))
        }
        if let ticket { host.fieldTold(ticket) }
        host.type(String(command.dropFirst()))
        host.press(FakeHost.enter)
    }

    func finish() throws {
        try #require(host.settle { host.composer.phase == .choosing && host.panel != nil },
                     "no answer on screen: \(host.composer.phase) \(texts)")
    }

    func ask(_ command: String = "@improve see you at 3", versions: [String] = KRRig.versions,
             ticket: FieldTicket? = KRRig.element) throws {
        answers(versions)
        start(command, ticket: ticket)
        try finish()
    }

    func leaveAndComeBack() {
        host.send(.blur)
        host.focus()
        host.composer.setInputMode(.english)
    }

    func openList(_ ticket: FieldTicket? = KRRig.element) {
        host.type("@")
        if let ticket { host.fieldTold(ticket) }
    }

    func closeList() {
        host.send(.cancel)
    }

    func reopen() throws {
        try #require(texts.count > 1 && resultRow?.text == texts[1], "no row to reopen: \(texts)")
        host.press(FakeHost.down)
        host.press(FakeHost.enter)
    }
}

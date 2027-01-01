@testable import AllInOneIMECore
@testable import AllInOneIMEWire
import Foundation

final class ClipboardHost: WireHost, @unchecked Sendable {
    var offers = true
    var items: [ClipboardHistoryItem] = []
    var config = Config.default
    var foreground = true
    var takesPaste = true
    var pastesWithItsOwnKey = false
    var runsText = false
    var linesArePasted = false
    private(set) var linesPasted: [String] = []
    var version: UInt32? = 7
    private(set) var asked: [Int] = []
    private(set) var pastesPressed = 0
    private(set) var images: [String] = []
    private(set) var imagePastes: [Int] = []
    private(set) var imagesForCommand: [String] = []
    var imageFile: URL?
    private(set) var fieldsLeft = 0
    private(set) var panelShown = false
    private(set) var effects: [Composer.Effect] = []

    func services(for session: ComposerSession) -> SessionServices {
        var services = SessionServices(loadSettings: { [unowned self] in config })
        services.clipboardHistory = ClipboardHistoryServices(
            state: { [unowned self] in offers ? .recording : .unavailable }, items: { [unowned self] in items },
            canPassPasteKey: { true }, now: { ClipboardApp.now },
            imageFile: { [unowned self] id in
                imagesForCommand.append(id)
                return imageFile
            })
        return services
    }

    func takes(_ effect: Composer.Effect, in session: ComposerSession) -> Bool {
        effects.append(effect)
        switch effect {
        case .cancelConversion, .notice, .frontPause: return false
        default: return true
        }
    }

    func perform(_ output: SessionOutput, in session: ComposerSession) {}
    func panel(shown: Bool, in session: ComposerSession) { panelShown = shown }
    func ownsForeground(_ peer: WirePeer) -> Bool { foreground }
    func fieldLeft(in session: ComposerSession) { fieldsLeft += 1 }
    func readClipboard(id: Int, in session: ComposerSession) { asked.append(id) }
    func clipboardVersion() -> UInt32? { version }
    func pasteImage(id: String, paste: Int, in session: ComposerSession) {
        images.append(id)
        imagePastes.append(paste)
    }
    func runsWhatIsTyped(_ session: ComposerSession) -> Bool { runsText }
    func pastesLines(in session: ComposerSession) -> Bool { linesArePasted }
    func pasteLines(_ text: String, in session: ComposerSession) { linesPasted.append(text) }
    func pastesWithAnotherKey(_ session: ComposerSession) -> Bool { pastesWithItsOwnKey }

    func pressPaste(in session: ComposerSession) -> Bool {
        pastesPressed += 1
        return takesPaste
    }
}

final class ClipboardAnswers: @unchecked Sendable {
    private let lock = NSLock()
    private var events: [SessionEvent] = []

    func add(_ event: SessionEvent) {
        lock.lock()
        events.append(event)
        lock.unlock()
    }

    private func first(_ wanted: (SessionEvent) -> Bool) -> SessionEvent? {
        lock.lock()
        defer { lock.unlock() }
        return events.first(where: wanted)
    }

    func found(_ filter: String) async -> SessionEvent? {
        await event { if case .task(_, .clipboardFiltered(_, filter)) = $0 { true } else { false } }
    }

    func image() async -> SessionEvent? {
        await event { if case .task(_, .clipboardKeptImage) = $0 { true } else { false } }
    }

    private func event(_ wanted: (SessionEvent) -> Bool) async -> SessionEvent? {
        let deadline = Date().addingTimeInterval(60)
        while Date() < deadline {
            if let event = first(wanted) { return event }
            try? await Task.sleep(for: .milliseconds(5))
        }
        return nil
    }
}

final class ClipboardApp {
    static let now = Date(timeIntervalSince1970: 1_800_000_000)
    static let shot = ClipboardHistoryImage(id: "abc123", width: 640, height: 480, bytes: 2_048)

    let host: ClipboardHost
    let session: ComposerSession
    let answers = ClipboardAnswers()
    private(set) var outputs: [Output] = []
    private var time: UInt64 = 1000

    var commits: [String] {
        outputs.compactMap { if case let .commit(text, _, _, _) = $0 { text } else { nil } }
    }

    init(_ texts: [String] = ["gamma", "beta"], process: String = "notepad.exe", secure: Bool = false,
         peer: WirePeer = .trustedClient, on: Bool = true) {
        host = ClipboardHost()
        host.runsText = ComposerSession.isTerminal(process)
        session = Self.session(host, process: process, secure: secure, peer: peer)
        var items = texts.enumerated().map { ClipboardHistoryItem(text: $1, copiedAt: Self.now - Double($0) * 60) }
        items.append(ClipboardHistoryItem(image: Self.shot, copiedAt: Self.now - 600))
        host.items = items
        host.config.clipboardHistory = on ? nil : false
        session.onEvent = { [answers] in answers.add($0) }
        session.pushOutputs = { [unowned self] in outputs += $0 }
        _ = session.focus(serial: 1, field: nil)
    }

    static func session(_ host: WireHost, process: String, secure: Bool = false, peer: WirePeer = .trustedClient) -> ComposerSession {
        let composer = Composer(engine: LatinEngine())
        composer.setInputMode(.english)
        let field = WireField(app: "win:" + process, process: process, secure: secure, scopes: [0], layout: "00000409")
        return ComposerSession(sid: 1, field: field, peer: peer, composer: composer, host: host, allowsForeground: true, enqueue: { $0() })
    }

    @discardableResult
    func press(_ key: WireKey, context: WireContext? = nil) -> Bool {
        time += 100
        let answer = session.keyDown(KeyFrame(sid: 1, t: time, key: key, ctx: context))
        outputs += answer.outputs
        return answer.handled
    }

    @discardableResult
    func controlV() -> Bool {
        press(WireKey(vk: 0x56, scan: 0x2F, text: "\u{16}", textIgnoringModifiers: "v", modifiers: [.control, .leftControl]))
    }

    func control(down: Bool) {
        time += 100
        let key = WireKey(vk: 0x11, scan: 0x1D, modifiers: down ? [.control, .leftControl] : [])
        let frame = KeyFrame(sid: 1, t: time, key: key)
        outputs += (down ? session.keyDown(frame) : session.keyUp(frame)).outputs
    }

    func tapControl() {
        control(down: true)
        control(down: false)
    }

    @discardableResult
    func enter() -> Bool { press(WireKey(vk: 0x0D, scan: 0x1C, text: "\r")) }

    func type(_ text: String, context: WireContext? = nil) {
        for character in text {
            guard let key = GoldenWriter.usKey(character) else { continue }
            press(WireKey(vk: key.vk, scan: key.scan, text: String(character), textIgnoringModifiers: String(character),
                          modifiers: key.shift ? [.shift, .leftShift] : []), context: context)
        }
    }

    func outputsOf(_ body: (ComposerSession) -> [Output]) { outputs += body(session) }

    func focus(_ field: WireField) { outputs += session.focus(serial: 2, field: field) }

    func answer(_ clipboard: String) {
        guard let id = host.asked.last else { return }
        session.clipboardRead(.text(clipboard), id: id)
    }

    func open(clipboard: String = "gamma") -> Bool {
        guard controlV() else { return false }
        answer(clipboard)
        return session.clipboardShown
    }
}

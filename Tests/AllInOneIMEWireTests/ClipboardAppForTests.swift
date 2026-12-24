import AllInOneIMECore
@testable import AllInOneIMEWire
import Foundation

final class ClipboardHost: WireHost, @unchecked Sendable {
    var offers = true
    var foreground = true
    var takesPaste = true
    var pastesWithItsOwnKey = false
    var runsText = false
    var readsSelection = true
    private(set) var asked: [Int] = []
    private(set) var pastesPressed = 0
    private(set) var images: [String] = []
    private(set) var imagesForCommand: [(id: String, paste: Int)] = []
    private(set) var fieldsLeft = 0
    private(set) var panelShown = false
    private(set) var effects: [Composer.Effect] = []

    func perform(_ effect: Composer.Effect, in session: ComposerSession) { effects.append(effect) }
    func panel(shown: Bool, in session: ComposerSession) { panelShown = shown }
    func ownsForeground(_ peer: WirePeer) -> Bool { foreground }
    func fieldLeft(in session: ComposerSession) { fieldsLeft += 1 }
    func readClipboardList(id: Int, in session: ComposerSession) { asked.append(id) }
    func pasteImage(id: String, in session: ComposerSession) { images.append(id) }
    func readKeptImage(id: String, paste: Int, in session: ComposerSession) { imagesForCommand.append((id, paste)) }
    func runsWhatIsTyped(_ session: ComposerSession) -> Bool { runsText }
    func usesSelection(_ session: ComposerSession) -> Bool { readsSelection }
    func offersClipboardList(in session: ComposerSession) -> Bool { offers }
    func pastesWithAnotherKey(_ session: ComposerSession) -> Bool { pastesWithItsOwnKey }

    func pressPaste(in session: ComposerSession) -> Bool {
        pastesPressed += 1
        return takesPaste
    }
}

final class ClipboardApp {
    static let now = Date(timeIntervalSince1970: 1_800_000_000)
    static let shot = ClipboardHistoryImage(id: "abc123", width: 640, height: 480, bytes: 2_048)

    let host: ClipboardHost
    let session: ComposerSession
    private(set) var outputs: [Output] = []
    private var time: UInt64 = 1000

    var commits: [String] {
        outputs.compactMap { if case let .commit(text, _, _, _) = $0 { text } else { nil } }
    }

    init(_ texts: [String] = ["gamma", "beta"], secure: Bool = false, peer: WirePeer = .trustedClient, on: Bool = true) {
        host = ClipboardHost()
        session = Self.session(host, process: "notepad.exe", secure: secure, peer: peer)
        var items = texts.enumerated().map { ClipboardHistoryItem(text: $1, copiedAt: Self.now - Double($0) * 60) }
        items.append(ClipboardHistoryItem(image: Self.shot, copiedAt: Self.now - 600))
        var config = Config.default
        config.clipboardHistory = on ? nil : false
        session.makeClipboardList = { [items, config] _ in
            let services = ClipboardHistoryServices(state: { .recording }, items: { items }, canPassPasteKey: { true }, now: { Self.now })
            return ClipboardList(services: services, loadSettings: { config }, deliver: { _ in })
        }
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

    @discardableResult
    func enter() -> Bool { press(WireKey(vk: 0x0D, scan: 0x1C, text: "\r")) }

    func type(_ text: String, context: WireContext? = nil) {
        for character in text {
            guard let key = GoldenWriter.usKey(character) else { continue }
            press(WireKey(vk: key.vk, scan: key.scan, text: String(character), textIgnoringModifiers: String(character),
                          modifiers: key.shift ? [.shift, .leftShift] : []), context: context)
        }
    }

    func focus(_ field: WireField) { outputs += session.focus(serial: 2, field: field) }

    func answer(_ clipboard: String) {
        guard let id = host.asked.last else { return }
        session.clipboardReceived(.clipboard(.text(clipboard), id: id))
    }

    func open(clipboard: String = "gamma") -> Bool {
        guard controlV() else { return false }
        answer(clipboard)
        return session.clipboardShown
    }
}

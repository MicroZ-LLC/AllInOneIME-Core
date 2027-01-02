import AllInOneIMECore
import Foundation

final class SessionRecord {
    var field: WireField
    var session: ComposerSession?

    init(field: WireField) { self.field = field }
}

final class Connection: @unchecked Sendable {
    let id: ConnectionID
    let peer: WirePeer
    let queue: WireQueue
    var version: Int?
    var thread: WireThread
    var capabilities: Set<String> = []
    var settings: Bool {
        get { lock.guarded { hasSettings } }
        set { lock.guarded { hasSettings = newValue } }
    }
    var sessions: [UInt32: SessionRecord] = [:]
    var focused: UInt32?
    var keyTimes: [Double] = []
    var unacked: [UInt32: SentPush] = [:]
    var unackedBytes = 0
    var held: [UInt32: [Output]] = [:]
    private var lastID: UInt32 = 0
    private let lock = NSLock()
    private var open = true
    private var hasSettings = false

    init(id: ConnectionID, peer: WirePeer, queue: WireQueue) {
        self.id = id
        self.peer = peer
        self.queue = queue
        thread = .connection(id)
    }

    var isOpen: Bool {
        get { lock.guarded { open } }
        set { lock.guarded { open = newValue } }
    }

    func frame(_ message: EngineMessage) -> EngineFrame {
        lastID += 1
        return EngineFrame(v: version ?? WireVersion.current, id: lastID, message)
    }

    func error(re: UInt32?, _ code: WireErrorCode, _ message: String, versions: [Int]? = nil) -> EngineFrame {
        frame(.error(re: re, code: code, message: message, versions: versions))
    }
}

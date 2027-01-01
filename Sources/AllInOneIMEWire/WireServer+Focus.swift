import AllInOneIMECore
import Foundation

public struct WireCaret: Equatable, Sendable {
    public var rect: [Int]
    public var hwnd: UInt64?
    public var exact: Bool
    public var font: String?
}

extension WireServer {
    func focused(_ sid: UInt32, _ serial: UInt32, _ field: WireField?, on connection: Connection) -> (WireErrorCode, String)? {
        guard let record = connection.sessions[sid] else { return (.noSession, "no session \(sid)") }
        if let field {
            if let problem = Self.check(field) { return (.badMessage, problem) }
            record.field = field
        }
        if let other = connection.focused, other != sid, let session = connection.sessions[other]?.session {
            environment.log("connection \(connection.id): session \(sid) focused without a blur of \(other)")
            _ = session.blur(toAnotherField: true)
            connection.held[other] = nil
        }
        let session = record.session ?? makeSession(sid, record, on: connection)
        record.session = session
        connection.focused = sid
        let outputs = session.tellingInputMode(session.focus(serial: serial, field: field), to: connection.capabilities)
        if !outputs.isEmpty { pushApply(outputs, for: session, on: connection) }
        return nil
    }
}

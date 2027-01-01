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
        focus(session, serial: serial, field: field ?? (record.field == session.field ? nil : record.field), on: connection)
        return nil
    }

    func openedAgain(_ sid: UInt32, _ record: SessionRecord, as field: WireField, on connection: Connection) {
        record.field = field
        guard connection.focused == sid, let session = record.session, session.field != field else { return }
        focus(session, serial: session.focusSerial, field: field, on: connection)
    }

    private func focus(_ session: ComposerSession, serial: UInt32, field: WireField?, on connection: Connection) {
        let outputs = session.tellingInputMode(session.focus(serial: serial, field: field), to: connection.capabilities)
        if !outputs.isEmpty { pushApply(outputs, for: session, on: connection) }
    }
}

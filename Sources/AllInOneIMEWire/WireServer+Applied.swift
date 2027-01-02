import AllInOneIMECore

extension WireServer {
    func applied(_ push: UInt32, ok: Bool, reason: String?, _ context: WireContext?, on connection: Connection) -> String? {
        let sent = connection.unacked.removeValue(forKey: push)
        connection.unackedBytes -= sent?.bytes ?? 0
        let problem = context.flatMap { check($0, read: sent?.read == true) }
        guard let sent else { return problem }
        if !ok { environment.log("connection \(connection.id): apply \(push) refused: \((reason ?? "-").prefix(16))") }
        guard let session = connection.sessions[sent.sid]?.session else { return problem }
        if !ok, reason == "clicked" { session.typingClicked(push) }
        session.applied(push, ok: ok, context: problem == nil ? context : nil, sent: sent)
        if !connection.unacked.values.contains(where: { $0.sid == sent.sid }), let held = connection.held.removeValue(forKey: sent.sid) {
            send(held, for: session, on: connection)
        }
        return problem
    }

    @discardableResult func pushApply(_ outputs: [Output], for session: ComposerSession, on connection: Connection) -> UInt32? {
        guard connection.isOpen, connection.focused == session.sid, session.isFocused else { return nil }
        let compositionsOnly = outputs.allSatisfy { if case .composition = $0 { return true } else { return false } }
        if compositionsOnly, connection.unacked.values.contains(where: { $0.sid == session.sid }) {
            connection.held[session.sid] = outputs
            return nil
        }
        if let held = connection.held.removeValue(forKey: session.sid) { send(held, for: session, on: connection) }
        return send(outputs, for: session, on: connection)
    }
}

import AllInOneIMECore

extension WireServer {
    func applied(_ push: UInt32, ok: Bool, reason: String?, _ context: WireContext?, on connection: Connection) -> String? {
        let sent = connection.unacked.removeValue(forKey: push)
        connection.unackedBytes -= sent?.bytes ?? 0
        let problem = context.flatMap { check($0, read: sent?.read == true) }
        guard let sent else { return problem }
        if !ok { environment.log("connection \(connection.id): apply \(push) refused: \((reason ?? "-").prefix(16))") }
        guard let session = connection.sessions[sent.sid]?.session else { return problem }
        session.applied(push, ok: ok, context: problem == nil ? context : nil, sent: sent)
        if !connection.unacked.values.contains(where: { $0.sid == sent.sid }), let held = connection.held.removeValue(forKey: sent.sid) {
            send(held, for: session, on: connection)
        }
        return problem
    }
}

import Foundation

extension InputSession {
    func askFrontFieldAgain(id: Int) -> Bool {
        guard passwordField == .unknown, !secureInputActive(), agentPageContext, !fieldTextStaysHere,
              services.frontContextAllowed() else { return false }
        frontAwaitsField = (id, fieldSession)
        emit(.readPasswordField(focus: fieldSession))
        return true
    }

    func frontFieldAnswered(focus: Int) {
        guard let (id, asked) = frontAwaitsField else { return }
        guard asked != fieldSession || focus == fieldSession else { return }
        frontAwaitsField = nil
        if asked == fieldSession, frontMayBeRead() { return readFront(id) }
        log.notice("front context: not read, password field \(passwordField.map { "\($0)" } ?? "not told yet")")
        perform(composer.frontContextRefused(.privateField, id: id))
    }
}

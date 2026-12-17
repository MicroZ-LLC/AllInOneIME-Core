import Foundation

/// `@agent`'s prompt where it leaves for the coding agent, with the page it may take along (`withPage`), checked as it
/// goes (`Egress`): what hiding sensitive information hides goes as placeholders, which stay there (nothing comes back
/// to put them back in), and the notice says how many.
extension InputSession {
    /// `@agent` with `prompt`: the agent started in Terminal (`inBackground` false) or in the background, even if the
    /// field is gone by the time the page is read (`waitsForPage`). The composer said it started
    /// (`Composer.startInTerminal`); what was hidden is said after that, or after the page's title where one went along.
    func runAgent(_ prompt: String, inBackground: Bool) {
        if inBackground {
            withPage(prompt) { [weak self] prompt, page in
                guard let self, case let (sent, verdict)? = self.leavingForAgent(prompt) else { return }
                // Hidden: said now, with the page; once started (`agentStarted`) it would be said without what was hidden.
                if verdict.hiddenCount > 0, let page { self.say(self.composer.messages.startedInBackground + UIText.withPage(page)) }
                self.tasks.startAgent(sent, page: verdict.hiddenCount > 0 ? nil : page, with: self.services.startAgent)
                self.sayHidden(verdict)
            }
            return
        }
        // A custom agent without a command isn't offered; one emptied meanwhile starts nothing.
        guard let arguments = agent.terminalArguments(custom: agentCommand) else {
            log.error("@agent: no command for the custom agent")
            return
        }
        withPage(prompt) { [weak self] prompt, page in
            guard let self, case let (sent, verdict)? = self.leavingForAgent(prompt) else { return }
            do {
                try self.services.runInTerminal(arguments, sent)
                self.log.notice("@agent: \(self.agent.rawValue) started in a terminal (\(sent.count) chars)")
                if let page { self.say(self.composer.messages.openedTerminal + UIText.withPage(page)) }
                self.sayHidden(verdict)
            } catch {
                self.log.error("@agent: could not start the terminal: \(String(describing: error))")
                self.say(UIText.describe(error))
            }
        }
    }

    /// `prompt`, the page in it, as it may go to the agent (`Egress`, a hand-off: placeholders that stay), and what was
    /// hidden. Never refused here: the composer refused it during secure input as the key came.
    private func leavingForAgent(_ prompt: String) -> (String, Egress.Verdict)? {
        let verdict = Egress.check([prompt], to: .handOff, settings: composer.redaction())
        return verdict.sent([prompt]).flatMap(\.first).map { ($0, verdict) }
    }

    /// What `verdict` hid said after the notice up now (`Egress.told`): nothing where nothing was.
    private func sayHidden(_ verdict: Egress.Verdict) {
        guard verdict.hiddenCount > 0, let told = Egress.told(notice, hidden: verdict.hiddenCount, language: composer.messages.language) else { return }
        say(told)
    }
}

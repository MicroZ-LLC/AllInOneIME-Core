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

    /// `prompt` with the page `@agent` (or `@reply`) was typed in (`PageContext`) when that applies (a browser, the
    /// setting, the permission), read off the session's thread, as `render` puts them together (`@agent`'s:
    /// `PageContext.prompt`); `start` then gets it, with the page's title (nil: no page taken along, `prompt` as typed —
    /// at once). Until the page is in, the session waits (`waitsForPage`): the request starts even if the field is gone,
    /// but not once the field it was written in is told a password field meanwhile (`withholdLaunches`), as it wouldn't
    /// have started there told so before: what was written there stays here, and the notice says so.
    func withPage(_ prompt: String, render: @escaping @Sendable (PageContext, String) -> String = { $0.prompt(request: $1) },
                  _ start: @escaping (String, String?) -> Void) {
        guard agentPageContext, let page = wokenPage ?? pageSource() else { return start(prompt, nil) }
        if wokenPage == nil { page.wake() }  // typed fast (or pasted): asked for now
        wokenPage = nil  // given back once read
        pageLookedFor = -1  // another `@agent` in this field asks again
        let (log, focus) = (self.log, fieldSession)
        pageWaiters[tasks.readPage(page.reader())] = { [weak self] context in
            guard let self else { return }
            guard !self.launchWithheld(focus) else {
                log.notice("@agent: not started: its field was told a password field")
                return self.say(self.composer.messages.secureInputTerminal)
            }
            guard let context, !context.isEmpty else {
                log.notice("@agent: no page context")
                return start(prompt, nil)
            }
            let full = render(context, prompt)
            log.notice("@agent: page context \(full.count - prompt.count) chars")
            start(full, context.title.isEmpty ? context.url : context.title)
        }
    }

    /// The field that has the focus was told a password field just now (`takePasswordField`): a launch written in it that
    /// waits for the page doesn't start (`withPage`, `readPageContext`). One written in a field the focus left since learns
    /// it too (`passwordFieldTold` marks that field so); secure input coming on elsewhere, or another field told one, holds
    /// back no launch: neither is where it was written.
    func withholdLaunches() {
        if waitsForPage { launchesWithheld.insert(fieldSession) }
    }

    /// Whether a launch written in the field `focus` that waited for the page, the page in now, is held back
    /// (`withholdLaunches`). The fields marked are forgotten once no launch waits any more (each read it first).
    func launchWithheld(_ focus: Int) -> Bool {
        let withheld = launchesWithheld.contains(focus)
        if !waitsForPage { launchesWithheld = [] }
        return withheld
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

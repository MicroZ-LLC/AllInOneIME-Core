import Foundation

/// `@agent`'s prompt where it leaves for the coding agent, with the page it may take along (`withPage`), and a custom
/// terminal command's text, checked as they go (`Egress`) off the key's thread (`leaving`): what hiding sensitive
/// information hides goes as placeholders, which stay there (nothing comes back to put them back in), and the notice
/// says how many; nothing goes while the settings can't be read (`egressSettings`).
extension InputSession {
    /// The composer's ways out to an agent, a CLI or a web chat, set as the session starts: what hiding sensitive
    /// information hides (`Composer.redaction`, `egressSettings`), and a custom terminal command's text checked off the
    /// key's thread, its program started once that's done (`Composer.launchesChecked`, `launch(_:on:)`).
    func connectEgress() {
        composer.redaction = { [weak self] in
            guard let self else { return RedactionSettings() }
            return self.egressSettings()()
        }
        composer.launchesChecked = { [weak self] command, input in self?.launch(command, on: input) }
    }

    /// What hiding sensitive information hides, as what leaves for an agent, a CLI or a web chat goes by it, made on the
    /// session's thread and asked where it is checked: nil while the settings file can't be read (fail closed: the
    /// settings the session has then are the defaults, which hide nothing). The shell's answer
    /// (`SessionServices.redactionSettings`), read now; else the converter's loader, which throws then
    /// (`Converter.loadConfig`) and may read the file, read when asked (off the key's thread for a launch, `leaving`).
    func egressSettings() -> @Sendable () -> RedactionSettings? {
        if let read = services.redactionSettings {
            let settings = read()
            return { settings }
        }
        let (load, settings) = (services.converter.loadConfig, services.loadSettings().redaction)
        return { (try? load()) == nil ? nil : settings }
    }

    /// `@agent` with `prompt`: the agent started in Terminal (`inBackground` false) or in the background, even if the
    /// field is gone by the time the page is read (`waitsForPage`). The composer said it started
    /// (`Composer.startInTerminal`); what was hidden is said after that, or after the page's title where one went along.
    func runAgent(_ prompt: String, inBackground: Bool) {
        let (focus, withheld) = (fieldSession, composer.messages.secureInputTerminal)  // the field it was written in
        if inBackground {
            withPage(prompt) { [weak self] prompt, page in
                self?.leaving(prompt, from: focus, withheld: withheld) { [weak self] sent, verdict in
                    guard let self else { return }
                    // Hidden: said now, with the page; once started (`agentStarted`) it would be said without what was hidden.
                    if verdict.hiddenCount > 0, let page { self.say(self.composer.messages.startedInBackground + UIText.withPage(page)) }
                    self.tasks.startAgent(sent, page: verdict.hiddenCount > 0 ? nil : page, with: self.services.startAgent)
                    self.sayHidden(verdict)
                }
            }
            return
        }
        // A custom agent without a command isn't offered; one emptied meanwhile starts nothing.
        guard let arguments = agent.terminalArguments(custom: agentCommand) else {
            log.error("@agent: no command for the custom agent")
            return
        }
        withPage(prompt) { [weak self] prompt, page in
            self?.leaving(prompt, from: focus, withheld: withheld) { [weak self] sent, verdict in
                guard let self else { return }
                do {
                    try self.services.runInTerminal(arguments, sent)
                    self.log.notice("@agent: \(self.agent.rawValue) started in a terminal (\(sent.count) chars)")
                    if let page { self.say(self.composer.messages.openedTerminal + UIText.withPage(page)) }
                    self.sayHidden(verdict)
                } catch {
                    self.log.error("@agent: could not start the terminal: \(type(of: error)), \(private: String(describing: error))")
                    self.say(UIText.describe(error))
                }
            }
        }
    }

    /// A custom terminal command on `input` (`Composer.startInTerminal`): its text as its arguments get it
    /// (`CustomCommand.substituted`), checked as it leaves (`leaving`), then its program started in Terminal with it, and
    /// the notice saying what was hidden, as the composer says it where it checks the text itself.
    func launch(_ command: CustomCommand, on input: String) {
        leaving(command.substituted(input), from: fieldSession, withheld: composer.messages.secureInputCommand) { [weak self] sent, verdict in
            guard let self, self.launchInTerminal(command.arguments(for: sent)) else { return }
            self.say(self.composer.told(self.composer.messages.ranInTerminal, verdict) ?? "")
        }
    }

    /// A custom terminal command's program started in Terminal with `argv` (`Composer.Effect.launchInTerminal`): whether
    /// it started; why not is said.
    @discardableResult
    func launchInTerminal(_ argv: [String]) -> Bool {
        do {
            try services.launchInTerminal(argv)
            log.notice("custom command: terminal started (\(argv.count) arguments)")
            return true
        } catch {
            log.error("custom command: could not start the terminal: \(type(of: error)), \(private: String(describing: error))")
            say(UIText.describe(error))
            return false
        }
    }

    /// `text` as it may leave for an agent or a program (`Egress`, a hand-off: placeholders that stay), checked off the
    /// key's thread (`SessionTasks.check`: the hidden words and the key detectors over a long text, the settings as
    /// `egressSettings` reads them), and `go` given what goes and the verdict on the session's thread once that is in.
    /// The session waits for it as for the page (`waitsForPage`): it goes even if the field is gone by then, but not once
    /// the field it was written in (`focus`) is told a password field meanwhile (`launchWithheld`: `withheld` is said),
    /// nor while the settings can't be read (`Egress.unreadable` is said). The composer refused it during secure input as
    /// the key came: never refused here for that.
    func leaving(_ text: String, from focus: Int, withheld: String, _ go: @escaping (String, Egress.Verdict) -> Void) {
        checkWaiters[tasks.check([text], to: .handOff, settings: egressSettings())] = { [weak self] verdict in
            guard let self else { return }
            guard !self.launchWithheld(focus) else {
                self.log.notice("launch: not started: its field was told a password field")
                return self.say(withheld)
            }
            guard let sent = verdict.sent([text])?.first else {
                self.log.notice("launch: not started: the settings can't be read")
                return self.say(Egress.unreadable(language: self.composer.messages.language))
            }
            go(sent, verdict)
        }
    }

    /// `Effect.continueClaudeSession`: `followUp` (as typed) into the input method's own session in Terminal, hidden
    /// first by that session's own hiding (`SessionTasks.resume`), so that its placeholders go on from the rounds before.
    /// All off the key's thread. The notice says it opened and how many were hidden.
    func resumeSession(_ followUp: String) {
        let agent = composer.questionSessionAgent
        tasks.resume(followUp, in: services.converter.questionSessions[agent], settings: egressSettings(),
                     opened: composer.chatMessages.opened(agent), language: composer.messages.language,
                     with: SessionSendableBox(value: services.continueClaudeSession))
    }

    /// The page read for a launch (`TaskUpdate.page`), to what waits for it (`withPage`, `readPageContext`), with who the
    /// user is on it (`Config.yourName`), said with it (`PageContext.prompt`, `Prompt.replyMessage(_:page:)`).
    func pageRead(_ context: PageContext?, from id: TaskID) {
        pageWaiters.removeValue(forKey: id)?(context?.with(yourName: services.loadSettings().yourName))
    }

    /// `prompt` with the page `@agent` (or `@reply`) was typed in (`PageContext`) when that applies (a browser, the
    /// setting, the permission), read off the session's thread, as `render` puts them together (`@agent`'s:
    /// `PageContext.prompt`); `start` then gets it, with the page's title (nil: no page taken along, `prompt` as typed —
    /// at once). Until the page is in, the session waits (`waitsForPage`), and then for the shell's answer for the field
    /// it was written in where that is still on its way (`untoldLaunchField`, `afterFieldTold`): the request starts even
    /// if the field is gone, but not once that field is told a password field meanwhile (`withholdLaunches`), as it
    /// wouldn't have started there told so before: what was written there stays here, and the notice says so.
    func withPage(_ prompt: String, render: @escaping @Sendable (PageContext, String) -> String = { $0.prompt(request: $1) },
                  _ start: @escaping (String, String?) -> Void) {
        guard agentPageContext, let page = wokenPage ?? pageSource() else { return start(prompt, nil) }
        if wokenPage == nil { page.wake() }  // typed fast (or pasted): asked for now
        wokenPage = nil  // given back once read
        pageLookedFor = -1  // another `@agent` in this field asks again
        let (log, focus) = (self.log, untoldLaunchField())
        pageWaiters[tasks.readPage(page.reader())] = { [weak self] context in
            self?.afterFieldTold(focus) { [weak self] in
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
    }

    /// The field that has the focus, a launch written in it about to wait for the page (`withPage`, `readPageContext`):
    /// where the shell's answer for it (`askPasswordField`: asked as it took the focus, or now) is still on its way, the
    /// launch waits for that too once the page is in (`afterFieldTold`), whichever comes last.
    func untoldLaunchField() -> Int {
        askPasswordField()
        if passwordFieldAwaited, launchesHeld[fieldSession] == nil { launchesHeld[fieldSession] = [] }
        return fieldSession
    }

    /// `launch` (a launch written in the field `focus`, its page in) now, or once the shell's answer for that field is
    /// in, where it wasn't when it was written (`untoldLaunchField`): `releaseLaunches`. No answer, nothing goes; the
    /// shell answers each ask (the Mac: unknown where Accessibility can't tell in time).
    func afterFieldTold(_ focus: Int, _ launch: @escaping () -> Void) {
        guard launchesHeld[focus] != nil else { return launch() }
        launchesHeld[focus]?.append(launch)
    }

    /// The shell's answer for the field `focus` is in, and taken (`passwordFieldTold`): the launches written there that
    /// waited for it go on, one at a time (the others still waiting, so that `launchWithheld` forgets nothing meanwhile),
    /// each held back where that field is a password field (`launchWithheld`). One the shell couldn't tell (unknown)
    /// goes, as anywhere a field isn't known to be one (`nothingLeavesDevice`): what was typed for it is the user's.
    func releaseLaunches(_ focus: Int) {
        while let launch = launchesHeld[focus]?.first {
            launchesHeld[focus]?.removeFirst()
            launch()
        }
        launchesHeld[focus] = nil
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

    /// What `verdict` hid said after the notice up now (`Egress.told`): nothing where nothing was.
    private func sayHidden(_ verdict: Egress.Verdict) {
        guard verdict.hiddenCount > 0, let told = Egress.told(notice, hidden: verdict.hiddenCount, language: composer.messages.language) else { return }
        say(told)
    }
}

import Foundation

extension InputSession {
    func connectEgress() {
        composer.redaction = { [weak self] in
            guard let self else { return RedactionSettings() }
            return self.egressSettings()()
        }
        composer.launchesChecked = { [weak self] command, input in self?.launch(command, on: input) }
    }

    func egressSettings() -> @Sendable () -> RedactionSettings? {
        if let read = services.redactionSettings {
            let settings = read()
            return { settings }
        }
        let (load, settings) = (services.converter.loadConfig, services.loadSettings().redaction)
        return { (try? load()) == nil ? nil : settings }
    }

    func runAgent(_ prompt: String, inBackground: Bool) {
        let (focus, withheld) = (fieldSession, composer.messages.secureInputTerminal)
        if inBackground {
            let place = AgentPlace(app: app, place: composer.replyState.kept.ticket?.place)
            let returned = place.flatMap { place in services.keepAgentPlace(place).map { ReturningTask(place: place, began: $0) } }
            let start = startingAgentFromHere()
            say(returned?.place.started ?? composer.messages.startedInBackground)
            withPage(prompt) { [weak self] prompt, page in
                self?.leaving(prompt, to: .handOffThatComesBack, from: focus, withheld: withheld) { [weak self] sent, verdict in
                    guard let self else { return }
                    if let returned { return self.runReturningAgent(sent, page: page, verdict: verdict, start, returned) }
                    if verdict.hiddenCount > 0, let page { self.say(self.composer.messages.startedInBackground + UIText.withPage(page)) }
                    self.tasks.startAgent(
                        AgentPlace.askedAnywhere(sent), page: verdict.hiddenCount > 0 ? nil : page,
                        with: self.keepingHidden(verdict.restore, of: start))
                    self.sayHidden(verdict)
                }
            }
            return
        }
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

    func agentStartToldOnce(_ effects: [Composer.Effect]) -> [Composer.Effect] {
        let startsAgent = effects.contains { if case .startBackgroundAgent = $0 { true } else { false } }
        return startsAgent ? effects.filter { $0 != .notice(composer.messages.startedInBackground) } : effects
    }

    private func startingAgentFromHere() -> @Sendable (String) async throws -> String {
        let (start, started) = (services.startAgent, services.markAgentSpot())
        return { prompt in
            let id = try await start(prompt)
            started(id)
            return id
        }
    }

    private func keepingHidden(
        _ hidden: Redaction?, of start: @escaping @Sendable (String) async throws -> String
    ) -> @Sendable (String) async throws -> String {
        guard let hidden else { return start }
        let showHidden = services.showInAgentReply
        return { prompt in
            let id = try await start(prompt)
            showHidden(id, hidden)
            return id
        }
    }

    private struct ReturningTask {
        let place: AgentPlace
        let began: @Sendable (String) -> Void
    }

    private func runReturningAgent(
        _ sent: String, page: String?, verdict: Egress.Verdict,
        _ start: @escaping @Sendable (String) async throws -> String,
        _ returned: ReturningTask
    ) {
        if let page { say(returned.place.started + UIText.withPage(page)) }
        let began = returned.began
        let startAndReturn: @Sendable (String) async throws -> String = { prompt in
            let id = try await start(prompt)
            began(id)
            return id
        }
        tasks.startAgent(returned.place.asked(sent), page: nil, with: keepingHidden(verdict.restore, of: startAndReturn))
        sayHidden(verdict)
    }

    func launch(_ command: CustomCommand, on input: String) {
        leaving(command.substituted(input), from: fieldSession, withheld: composer.messages.secureInputCommand) {
            [weak self] sent, verdict in
            guard let self, self.launchInTerminal(command.arguments(for: sent)) else { return }
            self.say(self.composer.told(self.composer.messages.ranInTerminal, verdict) ?? "")
        }
    }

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

    func leaving(
        _ text: String, to sink: Egress.Sink = .handOff, from focus: Int, withheld: String,
        _ go: @escaping (String, Egress.Verdict) -> Void
    ) {
        checkWaiters[tasks.check([text], to: sink, settings: egressSettings())] = { [weak self] verdict in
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

    func resumeSession(_ followUp: String) {
        let agent = composer.questionSessionAgent
        tasks.resume(
            followUp, in: services.converter.questionSessions[agent], settings: egressSettings(),
            opened: composer.chatMessages.opened(agent), language: composer.messages.language,
            with: SessionSendableBox(value: services.continueClaudeSession))
    }

    func pageRead(_ context: PageContext?, from id: TaskID) {
        pageWaiters.removeValue(forKey: id)?(context?.with(yourName: services.loadSettings().yourName))
    }

    func withPage(
        _ prompt: String, render: @escaping @Sendable (PageContext, String) -> String = { $0.prompt(request: $1) },
        _ start: @escaping (String, String?) -> Void
    ) {
        guard agentPageContext, let page = wokenPage ?? pageSource() else { return start(prompt, nil) }
        if wokenPage == nil { page.wake() }
        wokenPage = nil
        pageLookedFor = -1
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

    func untoldLaunchField() -> Int {
        askPasswordField()
        if passwordFieldAwaited, launchesHeld[fieldSession] == nil { launchesHeld[fieldSession] = [] }
        return fieldSession
    }

    func afterFieldTold(_ focus: Int, _ launch: @escaping () -> Void) {
        guard launchesHeld[focus] != nil else { return launch() }
        launchesHeld[focus]?.append(launch)
    }

    func releaseLaunches(_ focus: Int) {
        while let launch = launchesHeld[focus]?.first {
            launchesHeld[focus]?.removeFirst()
            launch()
        }
        launchesHeld[focus] = nil
    }

    func withholdLaunches() {
        if waitsForPage { launchesWithheld.insert(fieldSession) }
    }

    func launchWithheld(_ focus: Int) -> Bool {
        let withheld = launchesWithheld.contains(focus)
        if !waitsForPage { launchesWithheld = [] }
        return withheld
    }

    private func sayHidden(_ verdict: Egress.Verdict) {
        guard verdict.hiddenCount > 0, let told = Egress.told(notice, hidden: verdict.hiddenCount, language: composer.messages.language)
        else { return }
        say(told)
    }
}

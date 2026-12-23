import Foundation

extension InputSession {
    func wakePageIfAgent() {
        let writingAgent = composer.draftCommand == .agent || composer.draftCommand == .reply && composer.replyTakesPage
        if wokenPage != nil, !writingAgent { return releasePage() }
        guard agentPageContext, wokenPage == nil, pageLookedFor != fieldSession, writingAgent else { return }
        pageLookedFor = fieldSession
        guard let page = pageSource() else { return }
        wokenPage = page
        page.wake()
    }

    func pageSource() -> PageSource? {
        fieldTextStaysHere ? nil : services.page(app)
    }

    func releasePage() {
        wokenPage?.release()
        wokenPage = nil
        pageLookedFor = -1
    }

    func readAttached(_ effect: Composer.Effect) {
        switch effect {
        case let .recognizeText(image, id):
            tasks.recognize(image, id: id, languages: ScreenText.languages(services.loadSettings()), with: services.recognizeText)
        case let .readFrontContext(id):
            readFront(id)
        case let .frontPause(id):
            tasks.frontPause(id, after: services.frontPause)
        default:
            break
        }
    }

    func attachedRead(_ update: TaskUpdate) -> [Composer.Effect] {
        switch update {
        case let .recognized(text, image, request):
            return composer.recognized(text, image: image, id: request)
        case let .recognitionFailed(error, request):
            return composer.recognitionFailed(composer.messages.reply.describe(failure: error), id: request)
        case let .front(outcome, request, focus):
            return frontAnswered(outcome, id: request, focus: focus)
        case let .frontPaused(request):
            return composer.frontPaused(id: request)
        default:
            return []
        }
    }

    func connectFrontContext() {
        composer.pageContextApplies = { [weak self] in
            self.map { !Features.frontContext && $0.agentPageContext && $0.pageSource() != nil } ?? false
        }
        composer.readsFrontContext = { [weak self] in self?.frontMayBeRead() ?? false }
        composer.frontFieldUntold = { [weak self] in self?.frontFieldUntold() ?? false }
        composer.readsWindow = { [weak self] in self?.services.frontContext != nil }
    }

    func frontMayBeRead() -> Bool {
        agentPageContext && !fieldTextStaysHere && (fieldMayBeReadOrAsks() || readTellsField) && services.frontContextAllowed()
    }

    func frontFieldUntold() -> Bool {
        agentPageContext && !fieldTextStaysHere && passwordField != .yes && !secureInputActive()
            && services.frontContextAllowed() && !frontMayBeRead()
    }

    func readFront(_ id: Int) {
        guard frontMayBeRead() else {
            if askFrontFieldAgain(id: id) { return }
            log.notice("front context: not read, password field \(passwordField.map { "\($0)" } ?? "not told yet")")
            return perform(composer.frontContextRefused(.privateField, id: id))
        }
        guard let reader = services.frontContext?(app) else { return perform(composer.frontContextRead(nil, id: id)) }
        tasks.readFront(reader, id: id, focus: fieldSession)
    }

    var readTellsField: Bool {
        !secureInputActive() && passwordField == .unknown && (currentField.chromiumBrowser || services.wakesTree(currentField.app))
    }

    func frontAnswered(_ outcome: FrontContextOutcome, id: Int, focus: Int) -> [Composer.Effect] {
        switch outcome {
        case var .read(context):
            context?.yourName = services.loadSettings().yourName
            if context?.isEmpty == false { tasks.frontPause(id, after: Composer.aheadFor) }
            return composer.frontContextRead(context, id: id)
        case let .refused(refusal):
            if refusal == .passwordField { passwordFieldTold(true, focus: focus) }
            return composer.frontContextRefused(refusal, id: id)
        case .timedOut:
            let words = InterfaceWords(language: composer.messages.language)
            return composer.frontContextFailed(FrontContext.timedOut(words, sending: composer.startsWhenFrontRead), id: id)
        }
    }

    func readPageContext(id: Int, _ start: @escaping (PageContext?) -> Void) {
        guard agentPageContext, let page = wokenPage ?? pageSource() else { return start(nil) }
        if wokenPage == nil { page.wake() }
        wokenPage = nil
        pageLookedFor = -1
        let (log, focus) = (self.log, untoldLaunchField())
        pageWaiters[tasks.readPage(page.reader())] = { [weak self] context in
            self?.afterFieldTold(focus) { [weak self] in
                if let self, self.launchWithheld(focus) {
                    log.notice("@reply: not sent: its field was told a password field")
                    _ = self.refusedForSecureInput(id: id, withheld: true)
                    return
                }
                guard let context, !context.isEmpty else {
                    log.notice("@agent: no page context")
                    return start(nil)
                }
                start(context)
            }
        }
    }

    func startReplyWithPage(_ input: String, id: Int, command: Command) {
        let base = PromptText(input, escapedLayers: composer.escapedLayers(for: input))
        readPageContext(id: id) { [weak self] context in
            guard let self else { return }
            let prompt = context.map { Prompt.replyMessageWithLayers(base, page: $0) } ?? base
            if let context {
                self.log.notice("@agent: page context \(prompt.text.count - input.count) chars")
                if self.composer.isComposing { self.replyWithPage = (input, prompt) }
                _ = context
            }
            self.startConversion(prompt.text, escapedLayers: prompt.escapedLayers, id: id, command: command)
            if context == nil { self.tellRepliesWithoutContext() }
        }
    }

    private func tellRepliesWithoutContext() {
        guard composer.replyContext?.isIntentAlone == true, notice != composer.messages.codeNotRun else { return }
        say(FrontContext.repliesWithoutContext(InterfaceWords(language: composer.messages.language)))
    }

    func startReplyPlanWithPage(outer: Command?, plan: CommandPlan, id: Int) {
        readPageContext(id: id) { [weak self] context in
            guard let self else { return }
            let page = context.map { Prompt.replyMessageWithLayers(PromptText(""), page: $0) } ?? PromptText("")
            if context != nil { self.log.notice("@agent: page context \(page.text.count) chars") }
            self.startConversion("", id: id, command: outer, plan: plan, replyPage: page)
            if context == nil { self.tellRepliesWithoutContext() }
        }
    }

    func refineTarget(for refinement: Refinement) -> (sent: String?, escapedLayers: [NSRange], generates: Bool) {
        switch refinement.request {
        case let .writing(_, input):
            return (nil, composer.escapedLayers(for: input), false)
        case let .command(command, input):
            if command == .reply, let page = replyWithPage, page.input == input {
                return (page.full.text, page.full.escapedLayers, true)
            }
            return (input, composer.escapedLayers(for: input), true)
        }
    }
}

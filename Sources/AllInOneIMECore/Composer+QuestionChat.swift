import Foundation

extension Composer {
    public struct ChatMessages: Equatable, Sendable {
        public var pasteIt: String
        public var copiedConversation: String
        public var secureInput: String
        public var openedSessions: [SessionAgent: String]

        public func opened(_ agent: SessionAgent) -> String { openedSessions[agent] ?? "" }

        public static func make(language: String) -> ChatMessages {
            let t = InterfaceWords(language: language)
            return ChatMessages(
                pasteIt: t.tr("对话已复制到剪贴板：粘贴进去接着聊", "The conversation is on the clipboard: paste it"),
                copiedConversation: t.tr("已复制对话", "Copied the conversation"),
                secureInput: t.tr(
                    "系统安全输入已开启（密码框或锁屏），对话没有发出去",
                    "Secure input is on (a password field or the lock screen): the conversation wasn't sent"),
                openedSessions: Dictionary(
                    uniqueKeysWithValues: SessionAgent.allCases.map { agent in
                        (
                            agent,
                            t.tr("已在终端打开输入法的 \(agent.shortName) 会话", "Opened the input method's \(agent.shortName) session in Terminal")
                        )
                    }))
        }

        public static var chinese: ChatMessages { make(language: "zh-Hans") }
        public static var english: ChatMessages { make(language: "en") }
    }

    public var isQuestionChat: Bool {
        guard let command = activeCommand, let request = refineRequest else { return false }
        switch request {
        case let .command(asked, _): guard asked == command, command == .question || command.isAICommand else { return false }
        case .writing: guard command.preset != nil else { return false }
        }
        switch phase {
        case .choosing, .translating: return true
        case .idle, .drafting, .failed: return false
        }
    }

    var chatIsAnswering: Bool {
        guard isQuestionChat, case .translating = phase else { return false }
        return true
    }

    public var typesRefine: Bool { canRefine || isRefining || chatIsAnswering }

    func failing(_ message: String) -> Phase {
        if chatIsAnswering { dropNextQuestion() }
        return .failed(message)
    }

    func dropNextQuestion() {
        if let engine, engine.snapshot().isComposing {
            engine.clearComposition()
            engineState = engine.snapshot()
        }
        clearHangul()
        (refineText, replyState.linePasted) = ("", false)
    }

    public var showsSavedAnswer: Bool { phase == .choosing && recalled != nil }

    public var savedAnswerDate: Date? { showsSavedAnswer ? recalled?.entry.date : nil }

    public var chatRounds: [QuestionChat.Round] { chatWorkedOut()?.rounds ?? [] }

    public var chatVersionPlaces: [[Int]] { chatWorkedOut()?.places ?? [] }

    struct ChatMemo {
        struct Source: Equatable {
            var first: String
            var turns: [Refinement.Turn]
            var latest: CandidateLine?
            var answering: Bool
            var ai: Bool
            var original: String
        }

        var source: Source
        var rounds: [QuestionChat.Round]
        var picks: [Choice]
        var latestStart: Int
        var defaultPick: Int
        var places: [[Int]] = []
    }

    private func chatWorkedOut() -> ChatMemo? {
        guard isQuestionChat else { return nil }
        let typed = sentWords, first = typed.isEmpty ? askedSelectionText ?? "" : typed
        let latest = result.versions.first, ai = isAIChat
        let source = ChatMemo.Source(
            first: first, turns: refinements, latest: latest, answering: chatIsAnswering, ai: ai,
            original: ai ? originalText : "")
        if let chatMemo, chatMemo.source == source { return chatMemo }
        let written = QuestionChat.rounds(first: first, turns: refinements, latest: latest?.text)
        if ai {
            let memo = aiChatMemo(source, written, original: source.original, complete: latest?.isComplete ?? true)
            chatMemo = memo
            return memo
        }
        let rounds = QuestionChat.shown(written, complete: latest?.isComplete ?? true)
        let latestComplete = latest?.isComplete ?? false
        let picks = QuestionChat.picks(rounds).map { pick in
            Choice(
                label: source.answering ? "" : pick.label, kind: pick.version == nil ? .answer : .version, text: pick.text,
                isComplete: pick.round < rounds.count - 1 || latestComplete)
        }
        let start = max(picks.count - max(rounds.last?.versions.count ?? 0, 1), 0)
        let memo = ChatMemo(source: source, rounds: rounds, picks: picks, latestStart: start, defaultPick: start)
        chatMemo = memo
        return memo
    }

    var sentRounds: [QuestionChat.Round] {
        if isAIChat {
            return chatRounds.map {
                QuestionChat.Round(
                    question: $0.question, answer: $0.answer,
                    versions: $0.versions.map { AICommand.labelled($0).text })
            }
        }
        guard case let .command(_, input)? = refineRequest else { return [] }
        let latest = result.versions.first
        return QuestionChat.shown(
            QuestionChat.rounds(first: input, turns: refinements, latest: latest?.text),
            complete: latest?.isComplete ?? true)
    }

    public var chatRound: Int { refinements.count + 1 }

    public var showsHandoff: Bool { isQuestionChat && phase == .choosing && handoffRequested }

    var chatPicks: [Choice] { chatWorkedOut()?.picks ?? [] }

    var chatChoices: [Choice]? {
        guard isQuestionChat else { return nil }
        return chatPicks.filter { !$0.label.isEmpty }
    }

    func chatDefaultPick(_ picks: [Choice]) -> Int {
        chatWorkedOut()?.defaultPick ?? 0
    }

    public var chatInsertChoice: Int? {
        guard isQuestionChat else { return nil }
        let picks = chatPicks, index = chatHighlight ?? chatDefaultPick(picks)
        guard picks.indices.contains(index), Self.picks(picks[index]) else { return nil }
        return index
    }

    public var chatHighlight: Int? {
        guard isQuestionChat, let index = highlightOverride else { return nil }
        return min(max(index, 0), max(chatPicks.count - 1, 0))
    }

    func chatHighlighted() -> Int {
        let picks = chatPicks, numbered = picks.indices.filter { !picks[$0].label.isEmpty }
        let fallback = numbered.firstIndex(of: chatDefaultPick(picks)) ?? 0
        return chatHighlight.flatMap { numbered.firstIndex(of: $0) } ?? fallback
    }

    func moveChatHighlight(by delta: Int) -> [Effect] {
        let picks = chatPicks
        guard !picks.isEmpty else { return [] }
        guard let index = chatHighlight else {
            highlightOverride = chatDefaultPick(picks)
            return [.showPanel]
        }
        highlightOverride = index + delta >= picks.count ? nil : max(index + delta, 0)
        return [.showPanel]
    }

    func keepingChatHighlight(_ change: () -> Void) {
        guard let index = chatHighlight, let before = chatWorkedOut() else { return change() }
        change()
        guard index >= before.latestStart, before.picks.indices.contains(index), before.picks[index].isComplete,
            let after = chatWorkedOut()
        else { return }
        let picked = before.picks[index]
        let same = after.picks.indices.dropFirst(after.latestStart).filter {
            after.picks[$0].kind == picked.kind && after.picks[$0].text == picked.text
        }
        if same.count == 1 { highlightOverride = same[0] }
    }

    func commitChatPick(_ index: Int?) -> [Effect] {
        let picks = chatPicks
        guard let index, picks.indices.contains(index), Self.picks(picks[index]) else { return [] }
        if picks[index].kind == .original, selection != nil, !showsReopenedResult { return finish(committing: "", selection: .kept) }
        if typesResults { return finish(committing: "", selection: .replaced) + [.typeOut(picks[index].text)] }
        return finish(committing: picks[index].text)
    }

    func answerIn() -> [Effect] {
        let earlier = chatWorkedOut()?.latestStart ?? 0
        if isQuestionChat, (highlightOverride ?? earlier) >= earlier { highlightOverride = nil }
        return rememberAnswer()
    }

    func rememberAnswer() -> [Effect] {
        guard remembersQuestions, phase == .choosing, recalled == nil, activeCommand == .question, askedSelectionText == nil,
            attachment == nil, !hasQuestionScreenshot, !secureInputActive(), let answer = result.versions.first, answer.isComplete,
            !answer.text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
        else { return [] }
        let question = sentText
        guard !question.isEmpty else { return [] }
        let rounds = QuestionChat.shown(QuestionChat.rounds(first: question, turns: refinements, latest: answer.text))
        let entry = QuestionHistory.Entry(rounds: rounds, date: now())
        questionHistory.record(entry)
        return [.rememberQuestion(entry)]
    }

    func reaskSaved() -> [Effect] {
        guard showsSavedAnswer, let entry = recalled?.entry else { return [] }
        guard entry.thread.count > 1, let last = refinements.last else { return reaskQuestion() }
        if let refusal = aiRefusal() { return [.notice(refusal), .showPanel] }
        if let engine, engine.snapshot().isComposing {
            engine.clearComposition()
            _ = convertComposition(engine)
        }
        refinements.removeLast()
        result = last.answer
        refineText = last.instruction
        handoffRequested = false
        return runRefine(fresh: true)
    }

    func loadThread(_ entry: QuestionHistory.Entry, command: Command) {
        let (first, turns, latest) = QuestionChat.turns(entry.thread)
        refineRequest = .command(command, input: first)
        refinements = turns
        result = ConversionResult(versions: [CandidateLine(latest, isComplete: true)])
        (refineText, replyState.linePasted) = ("", false)
        refineError = nil
        handoffRequested = false
        questionConversation = QuestionConversation(web: .only([]))
        providerAnswered = questionConversation?.id
    }

    func handleChatKey(_ event: KeyEvent) -> Response? {
        if putsLetters(event) { return .consumed(putLettersIntoRefine(event)) }
        guard isQuestionChat else { return nil }
        if let response = followUpPasteKey(event) ?? followUpAttachmentKey(event) { return response }
        let modifiers = event.modifiers.subtracting(.capsLock)
        if event.key == .escape, chatHighlight != nil {
            highlightOverride = nil
            return .consumed([.showPanel])
        }
        if event.key == .backspace, modifiers.isEmpty, chatHighlight != nil {
            highlightOverride = nil
            let typing = !refineText.isEmpty || composesLine
            return typing ? nil : .consumed([.showPanel])
        }
        if event.key == .escape, refineLine != nil {
            dropNextQuestion()
            return .consumed([.showPanel])
        }
        if event.key == .escape {
            return .consumed(showsSavedAnswer ? backToDraft() : finish(committing: "", selection: .kept))
        }
        let plain = modifiers.isEmpty
        if !plain { return handleChatReturn(event) }
        if event.key == .space, refineText.isEmpty, !composesLine { return .consumed() }
        return handleChatReturn(event)
    }

    private func handleChatReturn(_ event: KeyEvent) -> Response? {
        guard isQuestionChat, event.key == .enter || event.key == .keypadEnter else { return nil }
        switch event.modifiers.subtracting(.capsLock) {
        case []: return .consumed(continueChat())
        case .shift: return .consumed(commitChatPick(chatInsertChoice))
        default: return nil
        }
    }

    func continueChat() -> [Effect] {
        chatTextSelection = nil
        if let effects = retryAICommand() ?? aiChatEmptyReturn() { return effects }
        return typesRefine ? runRefine() : []
    }

    func handleHandoffKey(_ event: KeyEvent) -> Response? {
        let modifiers = event.modifiers.subtracting(.capsLock), primary = Modifiers.kind(modifierRoles.primary)
        if showsSavedAnswer, modifiers.contains(primary), modifiers.isSubset(of: [primary, .shift]),
            event.charactersIgnoringModifiers.lowercased() == "r"
        {
            return .consumed(reaskSaved())
        }
        let isReturn = event.key == .enter || event.key == .keypadEnter
        if isReturn, modifiers == primary, followUpWordsToPick { return .consumed(isQuestionChat ? continueChat() : runRefine()) }
        let chatCommand = activeCommand == .question || activeCommand?.isAICommand == true
        if isReturn, modifiers == primary, isLevelTwo, chatCommand, !(isQuestionChat && phase == .choosing) {
            return .consumed()
        }
        guard isQuestionChat, phase == .choosing, modifiers == primary, isReturn else { return nil }
        guard !handoffShown.isEmpty else { return .consumed() }
        handoffRequested = true
        return .consumed([.showPanel])
    }

    public var continueTarget: ChatHandoff.Destination? {
        guard isQuestionChat, phase == .choosing else { return nil }
        guard questionSession, !providerAnsweredHere else { return providerContinue ?? handoffShown.first }
        return offersSession ? handoffShown.first : sessionContinue ?? handoffShown.first
    }

    var providerAnsweredHere: Bool {
        providerAnswered != nil && providerAnswered == questionConversation?.id
    }

    var offersSession: Bool { !askedWithFront && !providerAnsweredHere }

    public func handOff(digit: Int) -> [Effect] {
        if digit == 0 { return continueTarget.map { handOff(to: $0) } ?? [] }
        let choices = handoffShown
        guard showsHandoff, digit > 0, choices.indices.contains(digit - 1) else { return [] }
        return handOff(to: choices[digit - 1])
    }

    public var handoffShown: [ChatHandoff.Destination] {
        guard !offersSession, let place = handoffChoices.firstIndex(of: .claudeSession) else { return handoffChoices }
        var choices = handoffChoices
        if !sessionAgentMissing, let own = questionSessionAgent.agentKind.map(ChatHandoff.Destination.init(agent:)), !choices.contains(own)
        {
            choices[place] = own
        } else {
            choices.remove(at: place)
        }
        return choices.isEmpty ? [.copy] : choices
    }

    var askedWithFront: Bool {
        if case .front? = attachment { return true }
        return false
    }

    public func handOff(to destination: ChatHandoff.Destination) -> [Effect] {
        guard isQuestionChat, phase == .choosing, destination != .claudeSession || offersSession else { return [] }
        _ = finishFollowUpWord()
        if destination != .copy {
            if secureInputActive() { return [.notice(chatMessages.secureInput), .showPanel] }
            if let refusal = aiRefusal() { return [.notice(refusal), .showPanel] }
        }
        if destination == .claudeSession, isAIChat || questionSessionAgent == .kiro, let agent = questionSessionAgent.agentKind {
            return handOff(to: ChatHandoff.Destination(agent: agent))
        }
        if destination == .claudeSession { return resumeSession() }
        var rounds = sentRounds
        let selected = askedSelectionInUse.flatMap { sentWords.isEmpty ? nil : $0 }
        let screenshot =
            askedWithFront
            ? nil
            : screenshotText(for: .question).flatMap { text in
                rounds.first?.question.hasSuffix(Prompt.withScreenshot("", text, undatedChat: attachedUndatedChat)) == true
                    ? text : nil
            }
        if selected != nil || screenshot != nil || askedWithFront, let shown = chatRounds.first, !rounds.isEmpty {
            rounds[0].question = shown.question
        }
        let followUp = refineText
        var front: FrontContext?
        if case let .front(.ready(read))? = attachment { front = read }
        let limit = FrontContext.limit(provider)
        var (hidden, shownPrompt) = (Egress.Verdict.asIs, "")
        func handoffPrompt(guide: String? = nil) -> String {
            let conversation = {
                ChatHandoff.prompt(
                    rounds, followUp: followUp, selection: selected, screenshot: screenshot,
                    front: front, limit: limit, guide: guide, hiding: $0,
                    undatedChat: self.attachedUndatedChat)
            }
            shownPrompt = conversation { $0 }
            guard destination != .copy else { return shownPrompt }
            hidden = sending(to: .handOff, composing: conversation)
            return hidden.sent([shownPrompt])?.first ?? ""
        }
        let handedOn = handoffPrompt()
        if case .unreadable = hidden { return [.notice(refusal(hidden, secure: chatMessages.secureInput)), .showPanel] }
        guard
            let action = ChatHandoff.action(
                destination, prompt: handedOn,
                copied: ChatHandoff.copied(
                    rounds, followUp: followUp, selection: selected,
                    screenshot: screenshot, front: front, limit: limit,
                    undatedChat: attachedUndatedChat),
                atAgent: pickedAgent, shown: shownPrompt, longest: Platform.current.terms.longestLink)
        else { return [] }
        func guided(_ sent: String) -> String {
            let asked = (rounds.map(\.question) + [followUp]).map(UserGuide.question(in:)).joined(separator: "\n")
            return userGuidePath.flatMap { UserGuide.isAbout(asked) ? handoffPrompt(guide: $0) : nil } ?? sent
        }
        let done = finish(committing: "", selection: .kept)
        switch action {
        case let .agent(agent, sent):
            let prompt = guided(sent)
            let start: Effect = agent == .claude ? .continueInClaudeCode(prompt: prompt) : .continueInAgent(agent, prompt: prompt)
            return done + [start, .notice(told(messages.opened(agent), hidden) ?? "")]
        case let .codex(sent):
            let prompt = guided(sent)
            return done + [
                .continueInCodex(prompt: prompt), .notice(told(messages.opened(named: SessionAgent.codex.displayName), hidden) ?? ""),
            ]
        case let .open(url, clipboard?):
            return done + [.copy(clipboard), .openLink(url), .notice(told(chatMessages.pasteIt, hidden) ?? "")]
        case let .open(url, nil):
            return done + [.openLink(url)] + (told(nil, hidden).map { [.notice($0)] } ?? [])
        case let .copy(text):
            return done + [.copy(text), .notice(chatMessages.copiedConversation)]
        }
    }
}

extension Composer {
    private func resumeSession() -> [Effect] {
        let followUp = refineText.trimmingCharacters(in: .whitespacesAndNewlines)
        let late = launchesChecked != nil
        let verdict = sending(late ? [] : [followUp], to: .handOff)
        guard let sent = verdict.sent([followUp])?.first else {
            return [.notice(refusal(verdict, secure: chatMessages.secureInput)), .showPanel]
        }
        let opened: [Effect] = late ? [] : [.notice(told(chatMessages.opened(questionSessionAgent), verdict) ?? "")]
        return finish(committing: "", selection: .kept) + [.continueClaudeSession(followUp: sent)] + opened
    }
}

extension Composer.Messages {
    public func opened(_ agent: AgentKind) -> String { opened(named: agentNames[agent] ?? agent.displayName()) }

    public func opened(named name: String) -> String { openedAgent.replacingOccurrences(of: "{agent}", with: name) }
}

import Foundation

public enum ClipboardContent: Equatable, Sendable {
    case text(String)
    case image(Data)
    case none
}

extension Composer {
    public enum Attachment: Equatable, Sendable {
        case screenshot(Screenshot)
        case copiedText(String)
        case front(Front)
    }

    public enum Screenshot: Equatable, Sendable {
        case recognizing
        case ready(ScreenText)
    }

    public static let maxImageBytes = 30 * 1024 * 1024

    public static let moreReplies = "Write three different replies."

    public internal(set) var attachment: Attachment? {
        get { replyState.attachment }
        set { replyState.attachment = newValue }
    }

    public var readFieldText: () -> FieldText? {
        get { replyState.readFieldText }
        set { replyState.readFieldText = newValue }
    }

    public var pageContextApplies: () -> Bool {
        get { replyState.pageContextApplies }
        set { replyState.pageContextApplies = newValue }
    }

    public var provider: Provider {
        get { replyState.provider }
        set { replyState.provider = newValue }
    }

    public var replyContext: ReplyContext? { replyState.context }

    public var replyTakesPage: Bool {
        draftCommand == .reply && selectionInUse == nil && attachment == nil && !replyState.frontRefused
            && !replyState.pageOff && pageContextApplies()
    }

    public func recognized(_ text: ScreenText?, id: Int) -> [Effect] { recognized(text, image: nil, id: id) }

    public func recognized(_ text: ScreenText?, image: PromptImage?, id: Int) -> [Effect] {
        if replyState.followUpRecognition == id { return forField(followUpScreenshotRead(text, image: image)) }
        return forField(screenshotRead(text, image: image, id: id))
    }

    public func recognitionFailed(_ message: String, id: Int) -> [Effect] {
        if replyState.followUpRecognition == id { return forField(followUpRecognitionFailed(message)) }
        guard replyState.recognitionID == id, case .screenshot(.recognizing)? = attachment else { return [] }
        replyState.recognitionID = nil
        replyState.startWhenRead = false
        attachment = nil
        return forField([.notice(message), .updateMarkedText, wantsPanel ? .showPanel : .hidePanel])
    }

    public var draftTakesScreenshot: Bool {
        guard !isLevelTwo, let command = draftCommand else { return false }
        return command.kind != .agents && command.kind != .settings
    }

    public var readingScreenshot: Bool {
        if case .screenshot(.recognizing)? = attachment { return true }
        return false
    }

    private func screenshotRead(_ text: ScreenText?, image: PromptImage?, id: Int) -> [Effect] {
        guard replyState.recognitionID == id, readingScreenshot else { return [] }
        replyState.recognitionID = nil
        let start = replyState.startWhenRead
        replyState.startWhenRead = false
        replyState.image = asksWithScreenshot ? image : nil
        let text = text ?? (replyState.image != nil && aiSeesImages() ? ScreenText(lines: []) : nil)
        guard let text, !text.text.isEmpty || (replyState.image != nil && aiSeesImages()) else {
            (attachment, replyState.image) = (nil, nil)
            return [.notice(messages.reply.noText), .updateMarkedText, .showPanel]
        }
        var effects: [Effect]
        if !isLevelTwo, draftCommand.map(Self.pastesScreenshot) ?? !asksWithScreenshot {
            attachment = nil
            effects = insertPasted(text.text)
        } else if draftCommand?.kind == .convert, selectionInUse != nil {
            attachment = nil
            effects = [.notice(messages.reply.screenshotUnused), .showPanel]
        } else {
            attachment = .screenshot(.ready(text))
            effects = [.updateMarkedText, .showPanel]
        }
        if start, !isLevelTwo, let command = draftCommand, command != .agent {
            setLevelOnePhase()
            effects += startAction().effects
        }
        return effects
    }

    static func pastesScreenshot(_ command: Command) -> Bool { !command.usesAI || command == .agent }

    func pasteScreenshot(_ image: Data) -> [Effect] {
        guard image.count <= Self.maxImageBytes else { return [.notice(messages.reply.imageTooLarge)] }
        replyState.counter += 1
        replyState.recognitionID = replyState.counter
        replyState.startWhenRead = false
        replyState.frontAside = nil
        attachment = .screenshot(.recognizing)
        return [.updateMarkedText, .showPanel, .recognizeText(image: image, id: replyState.counter)]
    }

    func pasteReplyMessage(_ clipboard: String) -> [Effect]? {
        guard draftCommand == .reply else { return nil }
        let limit = ReplyContext.Limits.message
        let text = ReplyContext.lastLines(Self.noteText(String(clipboard.suffix(limit * 2))), limit: limit)
        guard !text.isEmpty else { return [.notice(messages.nothingToPaste)] }
        replyState.recognitionID = nil
        replyState.startWhenRead = false
        replyState.frontAside = nil
        attachment = .copiedText(text)
        return [.updateMarkedText, .showPanel]
    }

    func removeAttachment() -> Bool {
        guard attachment != nil, let command = draftCommand, draft == "\(commandTrigger)\(command.name) " else { return false }
        if case .front? = attachment { replyState.pageOff = true }
        attachment = nil
        (replyState.frontID, replyState.frontAside, replyState.frontHeld) = (nil, nil, false)
        replyState.recognitionID = nil
        replyState.startWhenRead = false
        replyState.image = nil
        return true
    }

    func screenshotText(for command: Command) -> String? {
        if case .front? = attachment { return frontText(for: command) }
        guard case let .screenshot(.ready(text))? = attachment, !Self.pastesScreenshot(command) else { return nil }
        return text.text
    }

    func startReply(_ command: Command, typed: String) -> Response? {
        if let waiting = waitForFront() { return waiting }
        if readingScreenshot {
            replyState.startWhenRead = true
            return .consumed([.notice(messages.reply.reading), .showPanel])
        }
        guard command == .reply else { return nil }
        var message: String?
        var screen: ScreenText?
        var front: String?
        switch attachment {
        case let .copiedText(text)?: message = text
        case let .screenshot(.ready(text))?: screen = text
        case .front(.ready)?: front = frontText(for: command)
        case .screenshot(.recognizing)?, .front(.reading)?, nil: break
        }
        let (plan, snippets, codeLeft) = innerPlan(typed)
        let intent = plan.isEmpty ? plan.input(outputs: []) : typed
        var context = ReplyContext.make(intent: intent, selection: selectionInUse, message: message, screen: screen,
                                        window: front, field: readFieldText(), provider: provider, chinese: chineseCharacters)
        if case let .front(.ready(read))? = attachment {
            (context.yourName, context.followUp) = (read.yourName, read.latestIsYours)
            context.windowIsConversation = read.isConversation
            if case var .page(page) = read.source {
                page.yourName = read.yourName
                let latest = page.latestMail()
                (context.yourName, context.followUp) = (latest.yourName, latest.isYours == true)
                context.asksWhoWroteLatest = latest.isYours == nil
            }
        }
        if let screen { context.followUp = screen.transcript.latestIsYours }
        if context.isEmpty, !(pageContextApplies() && !replyState.frontRefused) { return .consumed([.notice(messages.reply.hint)]) }
        if let refusal = aiRefusal() { return .consumed([.updateMarkedText, .notice(refusal)]) }
        let isWithoutContext = context.isIntentAlone && !replyTakesPage
        let built = Prompt.replyMessageWithLayers(context)
        replyState.escapedPrompt = built
        let input = built.text
        replyState.context = context
        let id = beginRequest(command)
        let start: Effect
        if plan.isEmpty {
            refineRequest = .command(command, input: input)
            start = .startCommand(command, input: input, id: id)
        } else {
            refineRequest = nil
            start = .startPlan(outer: command, plan: plan, id: id)
        }
        var response = requestStarted(start, commands: [command] + snippets + plan.inner.map(\.command), codeLeft: codeLeft)
        if context.followUp { response.effects.append(.notice(FrontContext.followUp(InterfaceWords(language: messages.language)))) }
        if isWithoutContext, !codeLeft {
            response.effects.append(.notice(FrontContext.repliesWithoutContext(InterfaceWords(language: messages.language))))
        }
        return response
    }

    func requestStarted(_ start: Effect, commands: [Command], codeLeft: Bool) -> Response {
        .consumed([start, .updateMarkedText, .showPanel] + commands.map(used) + (codeLeft ? [.notice(messages.codeNotRun)] : []))
    }

    public func escapedLayers(for input: String) -> [NSRange] {
        replyState.escapedPrompt?.text == input ? replyState.escapedPrompt?.escapedLayers ?? [] : []
    }

    var replyChoices: [Choice] {
        var out: [Choice] = []
        let typed = sentText
        if !typed.isEmpty { out.append(Choice(label: "0", kind: .original, text: typed, isComplete: true)) }
        for (index, line) in result.versions.prefix(ReplyParser.maxReplies).enumerated() {
            out.append(Choice(label: String(index + 1), kind: .answer, text: line.text, isComplete: line.isComplete))
        }
        return out
    }

    func replyHighlight(_ choices: [Choice]) -> Int? {
        guard activeCommand == .reply else { return nil }
        return choices.firstIndex { $0.kind == .answer } ?? (sentText.isEmpty ? 0 : 1)
    }

    func commitReply(_ choice: Choice) -> [Effect]? {
        guard activeCommand == .reply, choice.kind == .answer, let selected = selection, !showsReopenedResult else { return nil }
        return finish(committing: selected.text + "\n" + choice.text, selection: .replaced)
    }

    public var offersMoreReplies: Bool { activeCommand == .reply && canRefine }

    func handleReplyKey(_ event: KeyEvent) -> Response? {
        let modifiers = event.modifiers.subtracting(.capsLock), primary = Modifiers.kind(modifierRoles.primary)
        guard activeCommand == .reply, isLevelTwo, modifiers == primary,
              event.charactersIgnoringModifiers.lowercased() == "r" else { return nil }
        guard offersMoreReplies else { return .consumed() }
        if let engine, engine.snapshot().isComposing {
            engine.clearComposition()
            refreshEngineState()
        }
        refineText = Self.moreReplies
        return .consumed(runRefine(fresh: true))
    }

    public struct ReplyMessages: Equatable, Sendable {
        public var hint: String
        public var reading: String
        public var noText: String
        public var unsupported: String
        public var imageTooLarge: String
        public var timedOut: String
        public var unreadable: String
        public var screenshotUnused: String
        public var language: String

        public func describe(_ problem: ScreenText.Problem) -> String {
            switch problem {
            case .unsupported: return unsupported
            case .noText: return noText
            case .timedOut: return timedOut
            }
        }

        public func describe(failure error: Error) -> String {
            (error as? ScreenText.Problem).map(describe) ?? unreadable
        }

        public func renamed(old: String, new: String) -> String {
            let t = InterfaceWords(language: language)
            let old = old.lowercased()
            guard !Command.off.contains(where: { $0.name == old }) else {
                return UIText.triggered(t.tr("你自己的 @\(old) 改名为 @\(new)", "Your own @\(old) is now @\(new)"))
            }
            return UIText.triggered(t.tr("你自己的 @\(old) 改名为 @\(new)：@\(old) 现在是内置命令", "Your own @\(old) is now @\(new): @\(old) is built in"))
        }

        public static func make(language: String, terms: PlatformTerms = Platform.current.terms) -> ReplyMessages {
            let t = InterfaceWords(language: language)
            let paste = terms.paste
            return ReplyMessages(
                hint: t.tr("先选中或复制对方的消息，或截图后按 \(paste)；也可以直接写要回什么",
                           "Select or copy their message, or take a screenshot and press \(paste); or write what to reply"),
                reading: terms.device == .mac
                    ? t.tr("正在本机识别截图（第一次较慢）…", "Reading the screenshot on this Mac (slower the first time)…")
                    : t.tr("正在本机识别截图（第一次较慢）…", "Reading the screenshot on this PC (slower the first time)…"),
                noText: t.tr("截图里没有认出文字", "No text found in the screenshot"),
                unsupported: t.tr("这台设备不能识别图片里的文字", "This device can't read text in images"),
                imageTooLarge: t.tr("图片太大：最多 30 MB", "The image is too large: 30 MB at most"),
                timedOut: t.tr("识别截图超时，再试一次", "Reading the screenshot took too long; try again"),
                unreadable: t.tr("截图识别失败，没有附上", "The screenshot couldn't be read, so it isn't attached"),
                screenshotUnused: t.tr("已有选中的文字，截图没有用上", "Text is selected: the screenshot wasn't used"),
                language: language)
        }

        public static var chinese: ReplyMessages { make(language: "zh-Hans") }
        public static var english: ReplyMessages { make(language: "en") }
    }
}

extension Composer.Messages {
    public var replyHint: String { reply.hint }
    public var screenshotUnused: String { reply.screenshotUnused }
}

struct ReplyState {
    var attachment: Composer.Attachment?
    var recognitionID: Int?
    var counter = 0
    var startWhenRead = false
    var context: ReplyContext?
    var readFieldText: () -> FieldText? = { nil }
    var pageContextApplies: () -> Bool = { false }
    var provider = Provider.bedrock
    var image: PromptImage?
    var followUp: Composer.Attachment?
    var followUpImage: PromptImage?
    var followUpRecognition: Int?
    var sentFollowUp: (text: ScreenText, image: PromptImage?)?
    var pastedSites: Set<String> = []
    var linePasted = false
    var sentLinePasted = false
    var seesImages: () -> Bool = { false }
    var readsFront: () -> Bool = { false }
    var frontUntold: () -> Bool = { false }
    var readsWindow: () -> Bool = { true }
    var frontID: Int?
    var frontDone = false
    var frontRefused = false
    var pageOff = false
    var frontAside: Composer.Front?
    var frontPause: (id: Int, text: String)?
    var frontPaused: String?
    var frontShown = false
    var frontHeld = false
    var frontHeldOn: Composer.HeldDraft?
    var frontHeldSaid = false
    var ahead = Composer.FrontAhead()
    var escapedPrompt: PromptText?
    var kept = KeptLinks()
    var rewriteChecks: [[String]: RewriteCheck.Result] = [:]

    mutating func draftEnded() {
        (kept.reopened, rewriteChecks) = (nil, [:])
        attachment = nil
        frontID = nil
        frontDone = false
        frontRefused = false
        pageOff = false
        frontAside = nil
        (frontPause, frontPaused, frontShown, frontHeld, frontHeldSaid, ahead) = (nil, nil, false, false, false, Composer.FrontAhead())
        recognitionID = nil
        startWhenRead = false
        context = nil
        image = nil
        escapedPrompt = nil
        (pastedSites, linePasted, sentLinePasted) = ([], false, false)
        followUpEnded()
    }

    mutating func followUpEnded() {
        followUp = nil
        followUpImage = nil
        followUpRecognition = nil
        sentFollowUp = nil
    }
}

import Foundation

extension Composer {
    public enum Front: Equatable, Sendable {
        case reading
        case ready(FrontContext)
    }

    public var readsFrontContext: () -> Bool {
        get { replyState.readsFront }
        set { replyState.readsFront = newValue }
    }

    public var frontFieldUntold: () -> Bool {
        get { replyState.frontUntold }
        set { replyState.frontUntold = newValue }
    }

    public var readingFrontContext: Bool { attachment == .front(.reading) }

    public var startsWhenFrontRead: Bool {
        (replyState.startWhenRead || replyState.frontHeld) && readingFrontContext || replyState.ahead.picked != nil
    }

    public static func takesFrontContext(_ command: Command) -> Bool {
        (command.kind == .generate || command.kind == .convert) && command.script == nil && command != .agent
    }

    public func frontContextRead(_ context: FrontContext?, id: Int) -> [Effect] {
        if let ahead = aheadRead(context, id: id) { return ahead }
        guard replyState.frontID == id, front == .reading else { return [] }
        replyState.frontID = nil
        let held = replyState.frontHeld
        (replyState.startWhenRead, replyState.frontHeld) = (false, false)
        var effects: [Effect] = [.updateMarkedText, .showPanel]
        if let context, !context.isEmpty {
            setFront(.ready(context), inUse: frontInUse(final: false))
            if held { effects = heldNotice() + effects }
            return forField(effects)
        }
        setFront(nil, inUse: false)
        effects.insert(.notice(FrontContext.nothingReadable(InterfaceWords(language: messages.language))), at: 0)
        guard held, replyState.frontHeldOn == heldDraft, !isLevelTwo, draftCommand != nil else { return forField(effects) }
        setLevelOnePhase()
        return forField(effects + startAction().effects)
    }

    func awaitsFrontContext(id: Int) -> Bool {
        replyState.ahead.reading?.id == id || replyState.frontID == id && front == .reading
    }

    public func frontContextRefused(_ refusal: FrontContextRefusal, id: Int) -> [Effect] {
        if replyState.ahead.reading?.id == id { replyState.frontRefused = true }
        if let ahead = aheadRead(nil, id: id) { return ahead }
        guard replyState.frontID == id, front == .reading else { return [] }
        replyState.frontID = nil
        replyState.frontRefused = true
        let held = replyState.frontHeld
        (replyState.startWhenRead, replyState.frontHeld) = (false, false)
        setFront(nil, inUse: false)
        var effects: [Effect] = [.updateMarkedText, .showPanel]
        if refusal == .passwordField || secureInputActive() {
            if held { effects.insert(.notice(messages.secureInputCommand), at: 0) }
            return forField(effects)
        }
        effects.insert(.notice(FrontContext.nothingReadable(InterfaceWords(language: messages.language))), at: 0)
        guard held, replyState.frontHeldOn == heldDraft, !isLevelTwo, draftCommand != nil else { return forField(effects) }
        setLevelOnePhase()
        return forField(effects + startAction().effects)
    }

    public func frontContextFailed(_ message: String, id: Int) -> [Effect] {
        if let ahead = aheadFailed(id: id) { return ahead }
        guard replyState.frontID == id, front == .reading else { return [] }
        replyState.frontID = nil
        (replyState.startWhenRead, replyState.frontHeld) = (false, false)
        setFront(nil, inUse: false)
        return forField([.notice(message), .updateMarkedText, wantsPanel ? .showPanel : .hidePanel])
    }

    public func frontPaused(id: Int) -> [Effect] {
        if let ahead = aheadPaused(id: id) ?? aheadStale(id: id) { return ahead }
        guard let pause = replyState.frontPause, pause.id == id, pause.text == frontRequest, !isLevelTwo else { return [] }
        replyState.frontPause = nil
        replyState.frontPaused = pause.text
        return forField([])
    }

    func forField(_ effects: [Effect]) -> [Effect] {
        let effects = effects + askFrontIfPointed(after: effects) + aheadEffects()
        guard draftInPanel, effects.contains(.updateMarkedText) else { return effects }
        let panel = effects.contains(.showPanel) || effects.contains(.hidePanel)
        return effects.filter { $0 != .updateMarkedText } + (panel ? [] : [.showPanel])
    }

    func askFrontIfPointed(after effects: [Effect]) -> [Effect] {
        defer { replyState.frontShown = frontOnDraft }
        guard !draft.isEmpty, !isLevelTwo else {
            replyState.frontPause = nil
            return []
        }
        let final = replyState.startWhenRead
        let panel: [Effect] = effects.contains(.showPanel) || effects.contains(.hidePanel) ? [] : [.showPanel]
        let moved = followFrontUse(final: final)
        guard frontWanted(final: final) else { return frontPauseEffects() + (moved ? panel : []) }
        replyState.frontPause = nil
        return [askFront()] + panel
    }

    private func frontPauseEffects() -> [Effect] {
        let text = frontRequest
        let bareReply = text.isEmpty && draftCommand == .reply
        guard frontTaken, replyState.frontPaused != text,
            bareReply || !text.isEmpty && !pointsAtFront(text, final: false) && pointsAtFront(text, final: true),
            replyState.frontAside != nil || frontWanted(final: false, paused: true)
        else {
            replyState.frontPause = nil
            return []
        }
        replyState.counter += 1
        replyState.frontPause = (replyState.counter, text)
        return [.frontPause(id: replyState.counter)]
    }

    func waitForFront() -> Response? {
        if let ahead = waitForAhead() { return .consumed(ahead) }
        if let held = heldForFront() { return .consumed(held) }
        guard readingFrontContext else { return nil }
        return .consumed(holdWhileReading())
    }

    private func heldForFront() -> [Effect]? {
        guard frontTaken else { return nil }
        if replyState.frontHeld, readingFrontContext { return holdWhileReading() }
        if frontTaken { replyState.frontPaused = frontRequest }
        followFrontUse(final: true)
        if frontWanted(final: true) || frontWanted(final: true, untold: true) { return holdForFront([askFront()]) }
        if !replyState.frontShown, frontOnDraft { return holdForFront([]) }
        return nil
    }

    private func holdForFront(_ ask: [Effect]) -> [Effect] {
        replyState.startWhenRead = false
        (replyState.frontHeld, replyState.frontHeldOn) = (readingFrontContext, heldDraft)
        return ask + heldNotice() + [.updateMarkedText, .showPanel]
    }

    private func holdWhileReading() -> [Effect] {
        replyState.startWhenRead = false
        (replyState.frontHeld, replyState.frontHeldOn) = (true, heldDraft)
        return [.notice(FrontContext.reading(InterfaceWords(language: messages.language))), .showPanel]
    }

    struct HeldDraft: Equatable {
        var draft: String
        var composing: String
        var oneAt: String?
        var row: String?
        var app: String?
    }

    private var heldDraft: HeldDraft {
        HeldDraft(draft: draft, composing: engineState.isComposing ? engineState.preedit : "", oneAt: nil, row: nil)
    }

    private func heldNotice() -> [Effect] {
        guard !replyState.frontHeldSaid, case .front(.ready)? = attachment else { return [] }
        replyState.frontHeldSaid = true
        return [.notice(FrontContext.sendAgain(InterfaceWords(language: messages.language)))]
    }

    func frontWanted(final: Bool, paused: Bool = false, text: String? = nil, untold: Bool = false) -> Bool {
        guard !draft.isEmpty, !replyState.frontDone, !replyState.frontRefused, attachment == nil, selection == nil,
            !selectionMayCome, !isLevelTwo, voice == .off, frontTaken
        else { return false }
        let text = text?.trimmingCharacters(in: .whitespacesAndNewlines) ?? frontRequest
        let replyPaused = paused || replyState.frontPaused == text
        guard !text.isEmpty || (final || replyPaused) && draftCommand == .reply,
            pointsAtFront(text, final: final || paused)
        else { return false }
        return (untold ? frontFieldUntold() : readsFrontContext()) && aiAllowed() && !secureInputActive()
    }

    private func pointsAtFront(_ text: String, final: Bool) -> Bool {
        draftCommand == .reply
            || FrontPointer.points(at: text, final: final || replyState.frontPaused == text, converts: draftCommand?.kind == .convert)
    }

    var frontTaken: Bool {
        guard Features.frontContext else { return false }
        guard let command = draftCommand, command != .question else { return false }
        return Self.takesFrontContext(command)
    }

    func frontInUse(final: Bool) -> Bool {
        guard frontTaken else { return false }
        let text = frontRequest
        return text.isEmpty || pointsAtFront(text, final: final)
    }

    var frontRequest: String {
        let text = draftCommand == nil ? String(draft.dropFirst(commandTrigger.count)) : sentWords
        return text.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    var frontOnDraft: Bool {
        if case .front? = attachment { return true }
        return false
    }

    var front: Front? {
        if case let .front(front)? = attachment { return front }
        return replyState.frontAside
    }

    private func setFront(_ value: Front?, inUse: Bool) {
        replyState.frontAside = nil
        if case .front? = attachment { attachment = nil }
        guard let value else { return }
        if inUse { attachment = .front(value) } else { replyState.frontAside = value }
    }

    func dropFrontForSelection() {
        guard front != nil else { return }
        (replyState.frontID, replyState.frontDone) = (nil, false)
        (replyState.startWhenRead, replyState.frontHeld) = (false, false)
        setFront(nil, inUse: false)
    }

    @discardableResult
    func followFrontUse(final: Bool) -> Bool {
        guard frontTaken, let current = front else { return false }
        var attached = false
        if case .front? = attachment { attached = true } else if attachment != nil { return false }
        let use = frontInUse(final: final)
        guard use != attached else { return false }
        setFront(current, inUse: use)
        return true
    }

    private func askFront() -> Effect {
        replyState.counter += 1
        replyState.frontID = replyState.counter
        replyState.frontDone = true
        replyState.startWhenRead = false
        attachment = .front(.reading)
        return .readFrontContext(id: replyState.counter)
    }

    func typedBesideFront(_ typed: String, saved: Bool = false) -> String {
        if saved {
            (replyState.frontDone, replyState.ahead.done) = (true, true)
            setFront(nil, inUse: false)
        }
        attachAheadIfChosen()
        followFrontUse(final: true)
        guard case .front(.ready)? = attachment else { return typed }
        if draftCommand?.kind == .convert { return keepingTheSecondName(of: typed, FrontPointer.remainder) }
        return FrontPointer.isOnlyPointer(typed) ? "" : typed
    }

    func withAttached(_ input: String, _ text: String) -> String {
        let built: PromptText
        if case let .front(.ready(front))? = attachment {
            built = Prompt.withFrontContextWithLayers(input, front, limit: FrontContext.limit(provider))
        } else {
            built = Prompt.withScreenshotWithLayers(input, text, undatedChat: attachedUndatedChat)
        }
        replyState.escapedPrompt = built
        return built.text
    }

    var attachedUndatedChat: Bool {
        guard case let .screenshot(.ready(text))? = attachment else { return false }
        return text.isUndatedChat
    }

    public var yourNameForText: String {
        guard activeCommand?.kind == .convert, case let .front(.ready(front))? = attachment else { return "" }
        return front.yourName
    }

    func frontText(for command: Command) -> String? {
        guard case let .front(.ready(front))? = attachment, Self.takesFrontContext(command) else { return nil }
        return front.text(limit: FrontContext.limit(provider))
    }

    var attachmentPutsAskFirst: Bool {
        switch attachment {
        case nil, .front?: return false
        case .screenshot?, .copiedText?: return true
        }
    }
}

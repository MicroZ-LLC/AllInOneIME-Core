import AllInOneIMECore
import Foundation

extension ComposerSession {
    public enum Origin: Sendable { case key, click, async }

    public func feed(from origin: Origin = .async, _ body: @escaping @Sendable (Composer) -> [Composer.Effect]) {
        whenAlive { [self] in run(from: origin, body) }
    }

    public func look(_ body: @escaping @Sendable (Composer?) -> Void) {
        enqueue { [self] in body(alive ? composer : nil) }
    }

    public func told(_ event: SessionEvent, from origin: Origin = .async) {
        whenAlive { [self] in
            if origin != .click || takesClicks { deliver(event, from: origin) }
        }
    }

    public func choose(_ choice: Int) { clicked(choice) { .pick($0) } }

    public func remove(_ choice: Int) { clicked(choice) { .delete($0) } }

    public func redraw() { whenAlive { [self] in send(panelNow()) } }

    private var takesClicks: Bool { isFocused && !input.keepsDraft }

    private func clicked(_ choice: Int, _ event: @escaping @Sendable (Int) -> SessionEvent) {
        whenAlive { [self] in
            guard takesClicks, let row = input.panelUp()?.shown.rows.firstIndex(where: { $0.choice == choice }) else { return }
            deliver(event(row), from: .click)
        }
    }

    public func ask(_ body: @escaping @Sendable (InputSession) -> [SessionOutput]) {
        whenAlive { [self] in act(from: .async) { body(input) } }
    }

    func receive(_ event: SessionEvent) {
        if let onEvent { return onEvent(event) }
        enqueue { [self] in
            if alive { deliver(event) } else { startsWhatWaited(event) }
        }
    }

    func map(_ effects: [Composer.Effect], from origin: Origin) -> [Output] { outputs(from: origin) { input.apply(effects) } }

    func run(from origin: Origin, _ body: (Composer) -> [Composer.Effect]) {
        act(from: origin) { input.apply(body(composer)) }
    }

    func deliver(_ event: SessionEvent, from origin: Origin = .async) {
        pasting.keysFollow = input.clipboardHoldsKeys
        defer { pasting.keysFollow = false }
        if case .timer(.voiceHold) = event, !isFocused || field.secure || input.keepsDraft { return }
        act(from: origin) { input.handle(event).outputs }
    }

    func act(from origin: Origin, ghost: GhostShowing.Source = .later, _ body: () -> [SessionOutput]) {
        ghostShowing.source = ghost
        let chip = showsTranslateChip
        var told = outputs(from: origin, body)
        if chip != showsTranslateChip { told += panelNow() }
        let outputs = tellingInputMode(told)
        ghostShowing.source = .later
        guard !outputs.isEmpty else { return }
        guard isFocused else {
            log("session \(sid): \(outputs.count) outputs for a field no longer focused: dropped")
            return
        }
        pushOutputs(outputs)
    }

    func outputs(from origin: Origin = .async, listed: Bool? = nil, _ body: () -> [SessionOutput]) -> [Output] {
        let listed = listed ?? clipboardShown
        let told = acting(from: origin, body)
        pasting.picks = listed && !clipboardShown
        let before = self.origin
        self.origin = origin
        defer { self.origin = before }
        var outputs = translated(told)
        if givesForeground { outputs.append(.allowForeground) }
        givesForeground = false
        clipboardForgotten()
        return outputs
    }

    func acting(from origin: Origin, _ body: () -> [SessionOutput]) -> [SessionOutput] {
        let before = self.origin
        self.origin = origin
        defer { self.origin = before }
        return body()
    }

    func send(_ outputs: [Output]) {
        guard !outputs.isEmpty, isFocused else { return }
        pushOutputs(outputs)
    }

    func whenAlive(_ body: @escaping @Sendable () -> Void) {
        enqueue { [self] in
            if alive { body() }
        }
    }

    func translated(_ told: [SessionOutput]) -> [Output] {
        var outputs: [Output] = [], check: ReplacementCheck?
        let lastPanel = told.lastIndex { if case .panel = $0 { true } else { false } }
        for (index, output) in told.enumerated() {
            switch output {
            case let .commit(text): outputs += pastesPicked(text) ? [] : put(text)
            case let .commitAfterKey(text): outputs += put(text, afterKey: true)
            case let .checkNextReplace(next): check = next
            case let .replace(text, range):
                outputs += check.map { putInPlace(text, $0) } ?? replaces(text, range)
                check = nil
            case let .typeOut(text): outputs += typeOut(text)
            case let .moveCaret(back, after): movesCaret(back, after: after)
            case let .panel(model): if index == lastPanel { outputs += panel(shown: model != nil) }
            case let .ghost(text): outputs += ghostTold(text, offers: false)
            case let .offer(offer): outputs += ghostTold(offer?.text, offers: true)
            case let .startTimer(timer, after): host.later(after) { [weak self] in self?.told(.timer(timer)) }
            case .notice, .noticeElsewhere, .open, .openAgent, .openSettings, .copy: host.perform(output, in: self)
            case let .platform(action): platform(action)
            case .readClipboard, .readField, .readPasswordField, .readBeforeRun, .readCaretOffset, .readConversation, .readSelection:
                outputs += read(output)
            case .keyboardLayout, .rowByKey, .rowsTookKey: break
            }
        }
        return outputs
    }

    private func read(_ output: SessionOutput) -> [Output] {
        switch output {
        case let .readClipboard(id): readsClipboard(id)
        case let .readField(id, focus): readField(id: id, focus: focus)
        case let .readConversation(focus, parts): readConversation(focus: focus, parts: parts)
        case let .readPasswordField(focus): return answer(.passwordField(field.secure, focus: focus))
        case let .readBeforeRun(id, focus): return answer(.beforeRun(context.map { $0.before + typedNow }, id: id, focus: focus))
        case let .readCaretOffset(id, focus): return answer(.caretOffset(context?.selection?.lowerBound, id: id, focus: focus))
        case let .readSelection(id): return answer(.selection(selected(in: context), id: id))
        default: break
        }
        return []
    }

    private func answer(_ event: SessionEvent) -> [Output] { translated(input.handle(event).outputs) }

    private func platform(_ action: PlatformAction) {
        switch action {
        case .passPasteKey: passesPasteKey()
        case let .pasteImage(id): pastesImage(id)
        case .setCapsLock: capsLockGoesOff = true
        case .startVoice, .stopVoice, .cancelVoice, .copyWeekStatsImage, .lockKeyboard, .reportPicture:
            host.perform(.platform(action), in: self)
        }
    }

    private func panel(shown wanted: Bool) -> [Output] {
        let shown = wanted && !input.keepsDraft
        host.panel(shown: shown, in: self)
        return tellPanel(shown || ghostShowing.up || showsTranslateChip)
    }

    func panelNow() -> [Output] { panel(shown: input.panelUp() != nil) }

    private func putInPlace(_ text: String, _ check: ReplacementCheck) -> [Output] {
        guard !check.expected.isEmpty, context?.before.hasSuffix(check.expected) == true else {
            return check.otherwise.isEmpty ? [] : put(check.otherwise)
        }
        let runs = Composer.actsInTerminal(text) && host.runsWhatIsTyped(self)
        return [.commit(text: runs ? Composer.oneLine(text) : text, deleteBefore: check.expected.utf16.count)]
    }

    private func replaces(_ text: String, _ range: Range<Int>?) -> [Output] {
        guard let selected = selected(in: context) else { return put(text) }
        let adds = range.map { $0.isEmpty && $0.lowerBound == selected.range?.upperBound } ?? false
        let text = adds ? selected.text + text : text
        learnsIfNotReplaced(selected, by: text)
        return put(text)
    }

    private func movesCaret(_ back: Int, after text: String?) {
        let steps = caretSteps(back, after: text)
        if typingOut != nil {
            typingOut?.caretBack = steps
        } else if let steps {
            host.perform(.moveCaret(back: steps, after: nil), in: self)
        }
    }
}

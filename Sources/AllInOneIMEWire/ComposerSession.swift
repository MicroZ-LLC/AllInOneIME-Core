import AllInOneIMECore
import Foundation

public final class ComposerSession: @unchecked Sendable {
    public let sid: UInt32
    public let peer: WirePeer
    var thread = WireThread.unknown
    public let composer: Composer
    public private(set) var field: WireField
    public private(set) var focusSerial: UInt32 = 0
    public private(set) var isFocused = false
    public private(set) var context: WireContext?
    public private(set) var caret: WireCaret?
    public let allowsForeground: Bool

    let host: WireHost
    let enqueue: @Sendable (@escaping @Sendable () -> Void) -> Void
    var pushOutputs: ([Output]) -> Void = { _ in }
    var askField: () -> UInt32? = { nil }
    let log: @Sendable (String) -> Void

    public var makeClipboardList: ((ComposerSession) -> ClipboardList?)?
    var clipboardList: ClipboardList?
    var clipboardNow: String?
    var clipboardAsked: (id: Int, version: UInt32?)?
    var clipboardVersion: UInt32?
    var deadKey: String?
    var imagePaste: (number: Int, focus: UInt32) = (0, 0)
    var pastePassesUntil: TimeInterval = 0

    public var makeAutocomplete: ((ComposerSession) -> AutocompleteLine?)?
    var suggesting = Suggesting()

    private(set) var panelShown = false
    var capsLockGoesOff = false
    private(set) var leaving = false
    lazy var holding = ShiftHolding(host.shiftHold)
    var hintsAtShiftHold = false
    lazy var voicing = VoiceHolding()
    lazy var typing = FieldTyping(composer: composer)
    var hintShown = false
    var inputMode = InputModeTelling()
    lazy var keptResult = makeKeptResult()
    public private(set) var keysTyped = 0
    private var secureNoticeShown = false
    var tracedCommits: [Int]?
    var drafts: DraftKeeper?
    var keptDraft: KeptDraft?
    var keptDrafts = 0
    var typingOut: TypingOut?, typedOut = 0
    var conversation = ConversationInput(), fieldReads: [UInt32: (WireContext?) -> Void] = [:]
    var alive = true
    private var keyInForeground: Bool?

    public init(
        sid: UInt32, field: WireField, peer: WirePeer, composer: Composer, host: WireHost, allowsForeground: Bool,
        enqueue: @escaping @Sendable (@escaping @Sendable () -> Void) -> Void,
        log: @escaping @Sendable (String) -> Void = { _ in }
    ) {
        self.sid = sid
        self.peer = peer
        self.composer = composer
        self.host = host
        self.allowsForeground = allowsForeground
        self.enqueue = enqueue
        self.log = log
        self.field = field
        composer.modifierRoles = .windows
        composer.readSelection = { [unowned self] in
            guard !self.textStaysHere, let context = self.context, !context.selText.isEmpty, self.host.usesSelection(self) else {
                return nil
            }
            return Composer.Selection(text: context.selText, range: context.selection)
        }
        composer.characterBeforeCaret = { [weak self] in
            guard let context = self?.context, context.selText.isEmpty else { return nil }
            return context.before.last
        }
        composer.tellsBeforeCaret = { [weak self] in self?.context != nil }
        composer.secureInputActive = { [unowned self] in self.field.secure }
        watchVoiceKey()
        applyIdentity()
    }

    func focus(serial: UInt32, field newField: WireField?) -> [Output] {
        var outputs: [Output] = []
        if let newField {
            let old = field, wasSecure = old.secure
            field = newField
            if newField.keepsNothing { context = nil }
            applyIdentity()
            if isFocused { outputs += autocompleteFocused() }
            if newField.secure, !wasSecure, isFocused {
                keptResult?.forgets()
                typingForgotten()
                voiceKeyForgotten()
                outputs += clipboardLeft()
                if composer.isComposing { outputs += map(composer.passwordFieldTakesOver(), from: .async) }
            }
            if isFocused {
                host.fieldChanged(in: self)
                if field != old { typingFocused() }
            }
        }
        if serial != focusSerial { context = nil }
        focusSerial = serial
        if !isFocused {
            isFocused = true
            secureNoticeShown = false
            context = nil
            host.sessionFocused(self)
            tracedFocus()
            typingFocused()
            if field.secure { keptResult?.forgets() }
            outputs += autocompleteFocused() + translateModeFocused()
            draftFocused()
            conversationFocused()
        }
        return outputs
    }

    func blur() -> [Output] {
        guard isFocused else { return [] }
        leaving = true
        defer { leaving = false }
        shiftHoldEnds()
        capsLockUp()
        voiceKeyForgotten()
        typingLeft()
        deadKey = nil
        let heard = keptDraft == nil ? map(composer.leftWhileListening(.focusLost), from: .async) : []
        let left = typingStops(insertingRest: true) + clipboardLeft() + autocompleteLeft() + heard
        let draft = keptDraft != nil || keepDraft() ? [] : map(composer.leaveField(), from: .async)
        let outputs = left + draft + hidePanel()
        keptResult?.follow()
        keptDraft?.asked = nil
        (isFocused, context) = (false, nil)
        host.fieldLeft(in: self)
        return outputs
    }

    func close() {
        guard alive else { return }
        for effect in composer.appTookMarkedText() {
            switch effect {
            case .hidePanel: host.panel(shown: false, in: self)
            default: host.perform(effect, in: self)
            }
        }
        keptResult?.follow()
        autocompleteClosed()
        alive = false
        (isFocused, context) = (false, nil)
        host.sessionClosed(self)
    }

    func endComposition(reason: String) -> [Output] {
        leaving = true
        keptDraft = nil
        let effects = reason == "timeout" ? composer.appTookMarkedText() : composer.leaveField()
        let outputs = clipboardLeft() + autocompleteLeft() + map(effects, from: .async) + hidePanel()
        keptResult?.follow()
        leaving = false
        return outputs + translateChipBack()
    }

    func applied(context: WireContext?, focus: UInt32, read: UInt32? = nil) {
        guard isFocused, focus == focusSerial else { return }
        if let context { self.context = context }
        typingOut?.heard = true
        send(draftRead(context, answering: read))
        fieldAnswered(context, read)
        if let read { autocompleteRead(context, answering: read) }
    }

    func caretReported(rect: [Int], hwnd: UInt64?, exact: Bool, font: String?) {
        caret = WireCaret(rect: rect, hwnd: hwnd, exact: exact, font: font)
        host.caretMoved(in: self)
        autocompleteCaretMoved()
    }

    func keyDown(_ frame: KeyFrame) -> (handled: Bool, outputs: [Output]) {
        traced(Self.read(frame.key)) { keyDownNow(frame) }
    }

    private func keyDownNow(_ frame: KeyFrame) -> (handled: Bool, outputs: [Output]) {
        if let context = frame.ctx { self.context = context }
        keyInForeground = nil
        defer { keyInForeground = nil }
        guard let key = Self.read(frame.key) else { return (false, []) }
        if key.key == .capsLock { return (false, capsLockDown(key)) }
        if case .modifier = key.key {
            if frame.key.isRepeat { return (false, []) }
            return (false, flagsChanged(key, t: frame.t))
        }
        let typed = typingOutBeforeKey(key)
        if typed.handled { return typed }
        drafts?.typedIn(self)
        let back = typed.outputs + settleKeptDraft(frame.ctx)
        if !back.isEmpty {
            let (handled, outputs) = typedOnLayout(frame, key)
            return (handled, back + outputs)
        }
        return typedOnLayout(frame, key)
    }

    func keyPressed(_ frame: KeyFrame, _ key: ReadKey) -> (handled: Bool, outputs: [Output]) {
        shiftHoldEnds()
        keysTyped += 1
        var gate: [Output] = []
        if field.secure {
            gate = clipboardLeft()
            if composer.isComposing { gate += map(composer.passwordFieldTakesOver(), from: .key) }
            if !secureNoticeShown, !key.text.isEmpty {
                secureNoticeShown = true
                host.perform(.notice(host.worded(Self.secureNotice, in: self)), in: self)
            }
            return (false, gate)
        }
        secureNoticeShown = false
        if composer.translateMode != nil { host.typedWhileTranslating(in: self) }
        if let written = composer.selection?.range, let now = frame.ctx?.selection, now != written {
            log("session \(sid): the selection moved under a command: given up")
            gate += map(composer.selectionMoved(), from: .key)
        }
        let event = key.event(modifiers: key.modifiers.subtracting(.sides))
        gate += map(composer.voiceEnded(before: event), from: .key)
        let list = clipboardKey(event)
        gate += list.outputs
        if let handled = list.handled { return (handled, gate + autocompleteLeft()) }
        let result = agentResultBeforeKey(event)
        gate += result.outputs
        if result.handled { return (true, gate) }
        let suggestion = autocompleteBeforeKey(event)
        gate += suggestion.outputs
        if suggestion.handled { return (true, gate) }
        let (learned, input) = (typingBeforeKey(event, frame.ctx), composer.input)
        let response = composer.handleKeyDownDrawingChatSelection(event)
        gate += map(response.effects, from: .key)
        typingAfterKey(event, response, learned: learned)
        if composer.input != input { inputSwitched(from: input) }
        return (response.handled, gate + autocompleteAfterKey(event, response) + translateChipBack())
    }

    func keyUp(_ frame: KeyFrame) -> (handled: Bool, outputs: [Output]) {
        keyInForeground = nil
        if let context = frame.ctx { self.context = context }
        let key = Self.read(frame.key)
        if key?.key == .capsLock { capsLockUp() }
        guard let key, case .modifier = key.key, !field.secure else { return (false, []) }
        return (false, flagsChanged(key, t: frame.t))
    }

    private func flagsChanged(_ key: ReadKey, t: UInt64) -> [Output] {
        guard !field.secure, keptDraft == nil else { return [] }
        let change = ModifierChange(key: key.key, modifiers: key.modifiers, timestamp: Double(t) / 1000)
        tracedModifiers(change)
        if let outputs = clipboardModifiers(change) { return outputs }
        shiftMoved(change)
        voiceKeyMoved(change)
        let input = composer.input
        composer.shiftTapSwitches = host.typingConfig.switchKey == .shift
        let effects = armingUnheard(
            composer.handleFlagsChanged(key: change.key, modifiers: change.modifiers, timestamp: change.timestamp))
        let outputs = map(effects, from: .key)
        typingFollows(effects, from: .click)
        voiceKeyFollowed(change)
        if composer.input != input { inputSwitched(from: input) }
        return outputs
    }

    public enum Origin: Sendable { case key, click, async }

    public func feed(from origin: Origin = .async, _ body: @escaping @Sendable (Composer) -> [Composer.Effect]) {
        enqueue { [self] in
            guard alive else { return }
            run(from: origin, body)
        }
    }

    public func look(_ body: @escaping @Sendable (Composer?) -> Void) {
        enqueue { [self] in body(alive ? composer : nil) }
    }

    func run(from origin: Origin, _ body: (Composer) -> [Composer.Effect]) {
        traced { runNow(from: origin, body) }
    }

    private func runNow(from origin: Origin, _ body: (Composer) -> [Composer.Effect]) {
        let effects = body(composer)
        let mapped = map(effects, from: origin)
        typingFollows(effects, from: origin)
        let outputs = tellingInputMode(mapped)
        guard !outputs.isEmpty else { return }
        guard isFocused else {
            log("session \(sid): \(outputs.count) outputs for a field no longer focused: dropped")
            return
        }
        pushOutputs(outputs)
    }

    func map(_ effects: [Composer.Effect], from origin: Origin) -> [Output] {
        var outputs: [Output] = []
        tracedCommits? += effects.compactMap(Self.committedLength)
        for effect in effects {
            switch effect {
            case .updateMarkedText:
                if !effects.contains(.showPanel), !effects.contains(.hidePanel) { outputs += panelNow() }
            case let .commit(text):
                outputs += put(text)
            case let .replaceSelection(text, selection):
                outputs += put(text)
                learnsIfNotReplaced(selection, by: text)
            case let .typeOut(text):
                outputs += typeOut(text)
            case let .commitAfterKey(text):
                outputs += put(text, afterKey: true)
            case let .moveCaret(back):
                let steps = caretSteps(back, after: effects)
                if typingOut != nil { typingOut?.caretBack = steps } else if let steps { host.perform(.moveCaret(back: steps), in: self) }
            case .showPanel:
                outputs += panel(shown: true)
            case .hidePanel:
                outputs += panel(shown: composing || clipboardShown || rowsShown)
            default:
                if case let .startVoice(id, _) = effect { voiceStarts(id) }
                if let refusal = refusal(of: effect, from: origin) {
                    outputs += refuse(effect, refusal, from: origin)
                } else {
                    if allowsForeground, Self.takesForeground(effect), !outputs.contains(.allowForeground) {
                        outputs.append(.allowForeground)
                    }
                    if case let .commandUsed(name) = effect { host.commandUsed(name, among: effects, in: self) }
                    host.perform(effect, in: self)
                }
            }
        }
        return outputs
    }

    func panelNow() -> [Output] { panel(shown: composer.wantsPanel || composing || clipboardShown || rowsShown) }

    func send(_ outputs: [Output]) {
        guard !outputs.isEmpty, isFocused else { return }
        pushOutputs(outputs)
    }

    func whenAlive(_ body: @escaping @Sendable () -> Void) {
        enqueue { [self] in
            if alive { body() }
        }
    }

    private func hidePanel() -> [Output] {
        guard panelShown else { return [] }
        panelShown = false
        caret = nil
        host.panel(shown: false, in: self)
        return [.panel(shown: false)]
    }

    private func panel(shown wanted: Bool) -> [Output] {
        let shown = wanted && keptDraft == nil
        host.panel(shown: shown, in: self)
        waitForOneAtList()
        return tellPanel(shown || suggesting.up || showsTranslateChip)
    }

    func tellPanel(_ shown: Bool) -> [Output] {
        guard shown != panelShown else { return [] }
        panelShown = shown
        if !shown { caret = nil }
        return [.panel(shown: shown)]
    }

    var composing: Bool { SessionText.panelInput(composer) != nil }

    var typedInForeground: Bool {
        if let keyInForeground { return keyInForeground }
        let owns = host.ownsForeground(peer)
        keyInForeground = owns
        return owns
    }

    public static let secureNotice = "Secure input: the input method is paused, keys go straight in"
    public static let untrustedNotice = "Not available in this app (it runs sandboxed)"
    public static let backgroundNotice = "Not run: the app isn't in the foreground"

    private func applyIdentity() {
        if let app = peer.app { field.app = app }
        if let process = peer.process { field.process = process }
        let terminal = Self.isTerminal(field.process)
        composer.appTakesKeysAfterInsert = !terminal
        composer.pastesIntoDraft = !terminal
    }

    public var textStaysHere: Bool {
        FieldInfo(app: field.app, terminal: Self.isTerminal(field.process)).textStaysHere
            || PasswordManagers.contains("win:" + field.process)
    }

    struct ReadKey {
        var key: Key
        var usage: UInt16
        var text: String
        var textIgnoringModifiers: String
        var modifiers: Modifiers
        var isRepeat: Bool
        var isDeadKey: Bool

        func event(modifiers: Modifiers) -> KeyEvent {
            var event = KeyEvent(
                key: key, usage: usage, characters: text, charactersIgnoringModifiers: textIgnoringModifiers,
                modifiers: modifiers, isRepeat: isRepeat)
            event.isDeadKey = isDeadKey
            return event
        }
    }

    static func read(_ wire: WireKey) -> ReadKey? {
        var modifiers = wire.modifiers
        let key: Key, usage: UInt16
        if let vk = wire.vk {
            let scan = UInt8(truncatingIfNeeded: wire.scan ?? 0)
            if [0x10, 0xA0, 0xA1].contains(vk), WindowsKeyCodes.isFakeShift(scanCode: scan, extended: wire.extended) { return nil }
            usage = wire.scan == nil ? 0 : WindowsKeyCodes.usage(scanCode: scan, extended: wire.extended)
            key = WindowsKeyCodes.key(virtualKey: vk, usage: usage)
            modifiers = WindowsKeyCodes.markingAltGraph(modifiers, rightAltDown: modifiers.contains(.rightOption))
        } else {
            usage = wire.usage ?? 0
            key = wire.key ?? .other
        }
        return ReadKey(
            key: key, usage: usage, text: wire.text, textIgnoringModifiers: wire.textIgnoringModifiers ?? wire.text,
            modifiers: modifiers, isRepeat: wire.isRepeat, isDeadKey: wire.isDeadKey)
    }
}

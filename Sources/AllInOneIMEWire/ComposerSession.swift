import AllInOneIMECore
import Foundation

public final class ComposerSession: @unchecked Sendable {
    public let sid: UInt32
    public let peer: WirePeer
    var thread = WireThread.unknown
    public let input: InputSession
    public private(set) var field: WireField
    public private(set) var focusSerial: UInt32 = 0
    public private(set) var isFocused = false
    public internal(set) var context: WireContext? { didSet { if field.secure, context != nil { context = nil } } }
    public private(set) var caret: WireCaret?
    public let allowsForeground: Bool

    let host: WireHost
    let enqueue: @Sendable (@escaping @Sendable () -> Void) -> Void
    var pushOutputs: ([Output]) -> Void = { _ in }
    var askField: () -> UInt32? = { nil }
    var onEvent: ((SessionEvent) -> Void)?
    var lastPush: UInt32?
    let log: @Sendable (String) -> Void

    var origin = Origin.async
    var givesForeground = false
    var pasting = ClipboardPasting()
    var ghostShowing = GhostShowing()
    var typedNow = ""
    var deadKey: String?
    private(set) var panelShown = false
    var capsLockGoesOff = false
    private(set) var leaving = false, privacyTurn = 0
    var holding = KeyHolding()
    private(set) var holdsKey = false
    var inputMode = InputModeTelling()
    public private(set) var keysTyped = 0
    var drafts: DraftKeeper?
    var draftPlace: DraftPlace?, draftsKept = 0
    var typingOut: TypingOut?, restSent: TypingOut?, typedOut = 0, typingUnsure: TypingUnsure?
    var puttingIn: [UInt32: @Sendable (Bool) -> Void] = [:]
    var fieldReads: [UInt32: (WireContext?) -> Void] = [:]
    public internal(set) var alive = true
    private var lingering: ComposerSession?
    private var keyInForeground: Bool?

    public var composer: Composer { input.composer }

    public init(
        sid: UInt32, field: WireField, peer: WirePeer, composer: Composer, keepsComposer: Bool = true, host: WireHost,
        allowsForeground: Bool, enqueue: @escaping @Sendable (@escaping @Sendable () -> Void) -> Void,
        log: @escaping @Sendable (String) -> Void = { _ in }
    ) {
        self.sid = sid
        self.peer = peer
        self.host = host
        self.allowsForeground = allowsForeground
        self.enqueue = enqueue
        self.log = log
        self.field = field
        composer.modifierRoles = .windows
        let mailbox = Mailbox()
        input = InputSession(composer: composer, keepsComposer: keepsComposer, services: SessionServices()) { event in
            mailbox.session?.receive(event)
        }
        mailbox.session = self
        applyIdentity()
        input.services = host.services(for: self)
        watchField()
        watchHeldKeys()
        watchClipboard()
        input.takesEffect = { [weak self] in self?.takes($0) ?? false }
        input.followsTyping = { [weak self] in self?.followsTyping ?? false }
    }

    private final class Mailbox: @unchecked Sendable {
        weak var session: ComposerSession?
    }

    func focus(serial: UInt32, field newField: WireField?) -> [Output] {
        var outputs: [Output] = []
        let old = field
        if let newField {
            field = newField
            let leavesPrivate = old.keepsNothing && !newField.keepsNothing
            if newField.keepsNothing || leavesPrivate {
                context = nil
                if newField != old { (typingUnsure, privacyTurn) = (nil, privacyTurn + 1) }
            }
            if newField.keepsNothing != old.keepsNothing { typingForgotten() }
            if newField.keepsNothing != old.keepsNothing || newField.layout != old.layout { deadKey = nil }
            applyIdentity()
            if isFocused, newField.secure && !old.secure || leavesPrivate { outputs += typedGoesIn() }
        }
        if serial != focusSerial {
            context = nil
            if isFocused { (typingOut, restSent, deadKey) = (nil, nil, nil) }
        }
        focusSerial = serial
        if !isFocused {
            isFocused = true
            context = nil
            host.sessionFocused(self)
            return outputs + fieldFocused()
        }
        guard newField != nil else { return outputs }
        host.fieldChanged(in: self)
        guard field != old else { return outputs }
        typingUnsure = nil
        return outputs + fieldFocused(again: true)
    }

    private func fieldFocused(again: Bool = false) -> [Output] {
        (fieldReads, inputMode.told) = ([:], nil)
        if typingOut?.settles == true { typingForgotten() }
        ghostShowing.left()
        typingUnsureFocused()
        if draftPlace.map({ $0.field != field }) ?? false { dropDraft() }
        let info = fieldInfo
        var outputs = outputs { again ? input.fieldChanged(info) : input.handle(.focus(info)).outputs }
        if let kept = host.inputKept(for: self), kept.language.map(composer.inputLanguages.contains) ?? composer.hasCode {
            composer.setInput(kept)
        }
        if textStaysHere {
            _ = input.fieldTold(nil)
            outputs += self.outputs { input.hideAgentResult() }
        }
        outputs += self.outputs { input.apply(composer.setTranslateMode(host.translateSession(in: self))) }
        draftFocused()
        if panelShown { outputs += panelNow() }
        return outputs + translateChipBack()
    }

    private func typedGoesIn() -> [Output] {
        typingForgotten()
        dropDraft()
        holding.ends()
        return outputs { input.apply(composer.passwordFieldTakesOver()) }
    }

    func blur(toAnotherField: Bool = false, told: WireContext? = nil) -> [Output] {
        guard isFocused else { return [] }
        leaving = true
        defer { leaving = false }
        capsLockUp()
        holding.ends()
        deadKey = nil
        let typed = typingLeaves(told)
        restSent = nil
        if let told { context = told }
        input.onLeaving = leaving(toAnotherField: toAnotherField)
        if toAnotherField, draftWaitsInAnEmptyField() { dropDraft() }
        let left = outputs { input.handle(.blur).outputs }
        draftWaits()
        ghostShowing.left()
        let outputs = typed + left + hidePanel()
        (isFocused, context, fieldReads) = (false, nil, [:])
        host.fieldLeft(in: self)
        return outputs
    }

    func close() {
        guard alive else { return }
        capsLockUp()
        _ = outputs { input.handle(.cancel).outputs + input.handle(.close).outputs }
        if ghostShowing.up { host.ghostChanged(in: self) }
        ghostShowing = GhostShowing()
        putInFails()
        alive = false
        lingering = input.waitsForPage ? self : nil
        (isFocused, context) = (false, nil)
        host.sessionClosed(self)
    }

    func startsWhatWaited(_ event: SessionEvent) {
        guard lingering != nil, case .task = event else { return }
        _ = input.handle(event)
        if !input.waitsForPage { lingering = nil }
    }

    func endComposition(reason: String) -> [Output] {
        dropDraft()
        leaving = true
        let outputs = outputs { input.handle(reason == "timeout" ? .cancel : .commit).outputs } + hidePanel()
        leaving = false
        return outputs + translateChipBack()
    }

    func caretReported(rect: [Int], hwnd: UInt64?, exact: Bool, font: String?) {
        caret = WireCaret(rect: rect, hwnd: hwnd, exact: exact, font: font)
        input.terminalTold(host.runsWhatIsTyped(self))
        host.caretMoved(in: self)
        ghostCaretMoved()
    }

    func keyDown(_ frame: KeyFrame) -> (handled: Bool, outputs: [Output]) {
        if let context = frame.ctx { self.context = context }
        keyInForeground = nil
        defer { keyInForeground = nil }
        guard let key = Self.read(frame.key) else { return (false, []) }
        if key.key == .capsLock { return (false, capsLockDown(key, t: frame.t)) }
        if case .modifier = key.key {
            return (false, frame.key.isRepeat ? [] : modifiersChanged(key, frame))
        }
        let ended = outputs { input.shiftHoldEnds() }, typed = typingOutBeforeKey(key, frame.ctx)
        if typed.handled { return (true, ended + typed.outputs) }
        drafts?.typedIn(self)
        let before = ended + typed.outputs + settleDraft(frame.ctx)
        let (handled, outputs) = typedOnLayout(frame, key)
        return (handled, before + outputs)
    }

    func keyPressed(_ frame: KeyFrame, _ key: ReadKey) -> (handled: Bool, outputs: [Output]) {
        keysTyped += 1
        if !field.secure, composer.translateMode != nil { host.typedWhileTranslating(in: self) }
        var event = key.event(modifiers: key.modifiers.subtracting(.sides))
        if isOwnPaste(event) { return (false, []) }
        if event.isRepeat, input.isPasteAnywhere(event) { return (clipboardActive, []) }
        if clipboardActive { event = Self.withoutHeldControl(event) }
        clipboardMayOpen(event)
        if frame.ctx == nil { clickedUnseen() }
        let gone = ghostBeforeKey(event, frame.ctx)
        var response = SessionResponse()
        pasting.keysFollow = input.clipboardPutsOnFound
        defer { pasting.keysFollow = false }
        let listed = clipboardShown, composing = composer.isComposing
        _ = acting(from: .key) {
            response = input.handle(.key(event, told(frame.ctx)))
            if !composing, composer.isComposing { response.outputs += input.fieldTold(ticket) }
            return []
        }
        typedNow = response.handled || !event.modifiers.isDisjoint(with: [.command, .control]) ? "" : event.printableText ?? ""
        ghostAfterKey(event, response, typed: typedNow)
        let outputs = gone + outputs(from: .key, listed: listed) { response.outputs }
        typedNow = ""
        let passedOn = pasting.takePassedOn()
        return (response.handled && !passedOn, outputs + translateChipBack())
    }

    func keyUp(_ frame: KeyFrame) -> (handled: Bool, outputs: [Output]) {
        keyInForeground = nil
        if let context = frame.ctx { self.context = context }
        let key = Self.read(frame.key)
        if key?.key == .capsLock { capsLockUp() }
        guard let key, case .modifier = key.key else { return (false, []) }
        return (false, modifiersChanged(key, frame))
    }

    private func modifiersChanged(_ key: ReadKey, _ frame: KeyFrame) -> [Output] {
        guard !input.keepsDraft else { return [] }
        let change = ModifierChange(key: key.key, modifiers: key.modifiers, timestamp: Double(frame.t) / 1000)
        heldKeyMoves(change)
        holdsKey = true
        defer { holdsKey = false }
        let outputs = outputs(from: .key) { input.handle(.modifiers(change, told(frame.ctx))).outputs }
        heldKeyMoved(change)
        return outputs
    }

    func hidePanel() -> [Output] {
        guard panelShown else { return [] }
        panelShown = false
        caret = nil
        host.panel(shown: false, in: self)
        return [.panel(shown: false)]
    }

    func tellPanel(_ shown: Bool) -> [Output] {
        guard shown != panelShown else { return [] }
        panelShown = shown
        if !shown { caret = nil }
        return [.panel(shown: shown)]
    }

    var typedInForeground: Bool {
        if let keyInForeground { return keyInForeground }
        let owns = host.ownsForeground(peer)
        keyInForeground = owns
        return owns
    }

    public static let untrustedNotice = "Not available in this app (it runs sandboxed)"
    public static let backgroundNotice = "Not run: the app isn't in the foreground"

    private func applyIdentity() {
        if let app = peer.app { field.app = app }
        if let process = peer.process { field.process = process }
    }
}

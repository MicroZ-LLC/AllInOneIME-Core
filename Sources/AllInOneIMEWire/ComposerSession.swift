import AllInOneIMECore
import Foundation

public protocol WireHost: AnyObject, Sendable {
    func perform(_ effect: Composer.Effect, in session: ComposerSession)
    func panel(shown: Bool, in session: ComposerSession)
    func caretMoved(in session: ComposerSession)
    func ownsForeground(_ peer: WirePeer) -> Bool
    func sessionClosed(_ session: ComposerSession)
    func sessionFocused(_ session: ComposerSession)
    func fieldChanged(in session: ComposerSession)
    func fieldLeft(in session: ComposerSession)
    func readClipboardList(id: Int, in session: ComposerSession)
    func pasteImage(id: String, in session: ComposerSession)
    func readKeptImage(id: String, paste: Int, in session: ComposerSession)
    func runsWhatIsTyped(_ session: ComposerSession) -> Bool
    func usesSelection(_ session: ComposerSession) -> Bool
    func offersClipboardList(in session: ComposerSession) -> Bool
    func pressPaste(in session: ComposerSession) -> Bool
    func pastesWithAnotherKey(_ session: ComposerSession) -> Bool
}

extension WireHost {
    public func caretMoved(in session: ComposerSession) {}
    public func ownsForeground(_ peer: WirePeer) -> Bool { true }
    public func sessionClosed(_ session: ComposerSession) {}
    public func sessionFocused(_ session: ComposerSession) {}
    public func fieldChanged(in session: ComposerSession) {}
    public func fieldLeft(in session: ComposerSession) {}
    public func readClipboardList(id: Int, in session: ComposerSession) {}
    public func pasteImage(id: String, in session: ComposerSession) {}
    public func readKeptImage(id: String, paste: Int, in session: ComposerSession) {
        session.feed { $0.pasted(ClipboardContent.none, id: paste) }
    }
    public func offersClipboardList(in session: ComposerSession) -> Bool { true }
    public func pressPaste(in session: ComposerSession) -> Bool { false }
    public func pastesWithAnotherKey(_ session: ComposerSession) -> Bool { false }
    public func runsWhatIsTyped(_ session: ComposerSession) -> Bool { ComposerSession.isTerminal(session.field.process) }
    public func usesSelection(_ session: ComposerSession) -> Bool { true }
}

public struct WirePeer: Equatable, Sendable {
    public enum Integrity: Int, Comparable, Sendable {
        case untrusted, low, medium, high, system
        public static func < (a: Integrity, b: Integrity) -> Bool { a.rawValue < b.rawValue }
    }

    public var pid: UInt32?
    public var process: String?
    public var app: String?
    public var integrity: Integrity
    public var appContainer: Bool

    public init(pid: UInt32? = nil, process: String? = nil, app: String? = nil, integrity: Integrity = .untrusted,
                appContainer: Bool = false) {
        self.pid = pid
        self.process = process
        self.app = app
        self.integrity = integrity
        self.appContainer = appContainer
    }

    public var trusted: Bool { integrity >= .medium && !appContainer }
}

public final class ComposerSession: @unchecked Sendable {
    public let sid: UInt32
    public let peer: WirePeer
    public let composer: Composer
    public private(set) var field: WireField
    public private(set) var focusSerial: UInt32 = 0
    public private(set) var isFocused = false
    public private(set) var context: WireContext?
    public private(set) var caret: (rect: [Int], hwnd: UInt64?, exact: Bool)?
    public let allowsForeground: Bool

    let host: WireHost
    let enqueue: @Sendable (@escaping @Sendable () -> Void) -> Void
    var pushOutputs: ([Output]) -> Void = { _ in }
    let log: @Sendable (String) -> Void

    public var makeClipboardList: ((ComposerSession) -> ClipboardList?)?
    var clipboardList: ClipboardList?
    var clipboardNow: String?
    var pastePassesUntil: TimeInterval = 0

    private var panelShown = false
    private var secureNoticeShown = false
    private var alive = true
    private var keyInForeground: Bool?

    public init(sid: UInt32, field: WireField, peer: WirePeer, composer: Composer, host: WireHost, allowsForeground: Bool,
                enqueue: @escaping @Sendable (@escaping @Sendable () -> Void) -> Void,
                log: @escaping @Sendable (String) -> Void = { _ in }) {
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
            guard !self.textStaysHere, let context = self.context, !context.selText.isEmpty, self.host.usesSelection(self) else { return nil }
            return Composer.Selection(text: context.selText, range: context.selection)
        }
        composer.characterBeforeCaret = { [weak self] in
            guard let context = self?.context, context.selText.isEmpty else { return nil }
            return context.before.last
        }
        composer.tellsBeforeCaret = { [weak self] in self?.context != nil }
        composer.secureInputActive = { [unowned self] in self.field.secure }
        applyIdentity()
    }

    func focus(serial: UInt32, field newField: WireField?) -> [Output] {
        var outputs: [Output] = []
        if let newField {
            let wasSecure = field.secure
            field = newField
            applyIdentity()
            if newField.secure, !wasSecure, isFocused {
                outputs = clipboardLeft()
                if composer.isComposing { outputs += map(composer.passwordFieldTakesOver(), from: .async) }
            }
            if isFocused { host.fieldChanged(in: self) }
        }
        focusSerial = serial
        if !isFocused {
            isFocused = true
            secureNoticeShown = false
            context = nil
            host.sessionFocused(self)
        }
        return outputs
    }

    func blur() -> [Output] {
        guard isFocused else { return [] }
        let outputs = clipboardLeft() + map(composer.leaveField(), from: .async) + hidePanel()
        isFocused = false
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
        alive = false
        isFocused = false
        host.sessionClosed(self)
    }

    func endComposition(reason: String) -> [Output] {
        let effects = reason == "timeout" ? composer.appTookMarkedText() : composer.leaveField()
        return clipboardLeft() + map(effects, from: .async) + hidePanel()
    }

    func applied(context: WireContext?) {
        if let context { self.context = context }
    }

    func caretReported(rect: [Int], hwnd: UInt64?, exact: Bool) {
        caret = (rect, hwnd, exact)
        host.caretMoved(in: self)
    }

    func keyDown(_ frame: KeyFrame) -> (handled: Bool, outputs: [Output]) {
        if let context = frame.ctx { self.context = context }
        keyInForeground = nil
        defer { keyInForeground = nil }
        guard let key = Self.read(frame.key) else { return (false, []) }
        if case .modifier = key.key {
            if frame.key.isRepeat { return (false, []) }
            return (false, flagsChanged(key, t: frame.t))
        }
        var gate: [Output] = []
        if field.secure {
            gate = clipboardLeft()
            if composer.isComposing { gate += map(composer.passwordFieldTakesOver(), from: .key) }
            if !secureNoticeShown, !key.text.isEmpty {
                secureNoticeShown = true
                host.perform(.notice(Self.secureNotice), in: self)
            }
            return (false, gate)
        }
        secureNoticeShown = false
        if let written = composer.selection?.range, let now = frame.ctx?.selection, now != written {
            log("session \(sid): the selection moved under a command: given up")
            gate += map(composer.selectionMoved(), from: .key)
        }
        let event = key.event(modifiers: key.modifiers.subtracting(.sides))
        let list = clipboardKey(event)
        gate += list.outputs
        if let handled = list.handled { return (handled, gate) }
        let response = composer.handleKeyDown(event)
        return (response.handled, gate + map(response.effects, from: .key))
    }

    func keyUp(_ frame: KeyFrame) -> (handled: Bool, outputs: [Output]) {
        if let context = frame.ctx { self.context = context }
        guard let key = Self.read(frame.key), case .modifier = key.key, !field.secure else { return (false, []) }
        return (false, flagsChanged(key, t: frame.t))
    }

    private func flagsChanged(_ key: ReadKey, t: UInt64) -> [Output] {
        guard !field.secure else { return [] }
        let change = ModifierChange(key: key.key, modifiers: key.modifiers, timestamp: Double(t) / 1000)
        if let outputs = clipboardModifiers(change) { return outputs }
        return map(composer.handleFlagsChanged(key: change.key, modifiers: change.modifiers, timestamp: change.timestamp), from: .key)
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
        let outputs = map(body(composer), from: origin)
        guard !outputs.isEmpty else { return }
        guard isFocused else {
            log("session \(sid): \(outputs.count) outputs for a field no longer focused: dropped")
            return
        }
        pushOutputs(outputs)
    }

    public func choose(row: Int) {
        enqueue { [self] in
            guard alive else { return }
            if !clipboardPicked(row) { run(from: .click) { $0.pickClicked(row) } }
        }
    }

    func map(_ effects: [Composer.Effect], from origin: Origin) -> [Output] {
        var outputs: [Output] = []
        for effect in effects {
            switch effect {
            case .updateMarkedText:
                if !effects.contains(.showPanel), !effects.contains(.hidePanel) { outputs += panelNow() }
            case let .commit(text), let .replaceSelection(text, _), let .typeOut(text):
                outputs.append(.commit(text: intoField(text)))
            case let .commitAfterKey(text):
                outputs.append(.commit(text: intoField(text), afterKey: true))
            case .showPanel:
                outputs += panel(shown: true)
            case .hidePanel:
                outputs += panel(shown: composing || clipboardShown)
            default:
                if let refusal = refusal(of: effect, from: origin) {
                    outputs += refuse(effect, refusal, from: origin)
                } else {
                    if allowsForeground, Self.takesForeground(effect), !outputs.contains(.allowForeground) {
                        outputs.append(.allowForeground)
                    }
                    host.perform(effect, in: self)
                }
            }
        }
        return outputs
    }

    func panelNow() -> [Output] { panel(shown: composer.wantsPanel || composing || clipboardShown) }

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

    private func panel(shown: Bool) -> [Output] {
        host.panel(shown: shown, in: self)
        guard shown != panelShown else { return [] }
        panelShown = shown
        if !shown { caret = nil }
        return [.panel(shown: shown)]
    }

    private var composing: Bool { SessionText.panelInput(composer) != nil }

    private func refusal(of effect: Composer.Effect, from origin: Origin) -> String? {
        guard Self.isPrivileged(effect) else { return nil }
        if !peer.trusted { return Self.untrustedNotice }
        if origin == .key {
            if keyInForeground == nil { keyInForeground = host.ownsForeground(peer) }
            if keyInForeground == false { return Self.backgroundNotice }
        } else if case .readFrontContext = effect, !host.ownsForeground(peer) {
            return Self.backgroundNotice
        }
        return nil
    }

    private func refuse(_ effect: Composer.Effect, _ notice: String, from origin: Origin) -> [Output] {
        log("session \(sid): refused \(Self.kind(of: effect)) (\(peer.trusted ? "not in the foreground" : "untrusted client"))")
        host.perform(.notice(notice), in: self)
        switch effect {
        case let .startCommand(_, _, id), let .search(_, id), let .listAgents(id), let .previewReminder(_, id),
             let .startRun(_, _, id), let .startScript(_, _, _, id, _), let .reask(_, _, id), let .startPlan(_, _, id),
             let .startRefine(_, id):
            return map(composer.fail(notice, id: id), from: origin)
        case let .readClipboard(id):
            return map(composer.pasted(nil, id: id), from: origin)
        case let .readFrontContext(id):
            return map(composer.frontContextFailed(notice, id: id), from: origin)
        case let .recognizeText(_, id):
            return map(composer.recognitionFailed(notice, id: id), from: origin)
        case let .startVoice(id, _):
            return map(composer.voiceFailed(notice, id: id), from: origin)
        default:
            return []
        }
    }

    static func isPrivileged(_ effect: Composer.Effect) -> Bool {
        switch effect {
        case let .startRefine(refinement, _):
            return isConversationRound(refinement)
        case .startCommand, .search, .open, .openLink, .runInTerminal, .continueInClaudeCode, .continueInAgent, .continueInCodex,
             .continueClaudeSession, .launchInTerminal, .startBackgroundAgent, .listAgents, .openSettings, .openSettingsAt, .saveNote,
             .previewReminder, .addReminder, .startRun, .startScript, .startBackgroundScript, .sendMessage,
             .rememberQuestion, .reask, .startPlan, .copy, .copyWeekStatsImage, .readClipboard, .readFrontContext,
             .recognizeText, .startVoice, .armVoice, .report:
            return true
        case .updateMarkedText, .commit, .commitAfterKey, .replaceSelection, .typeOut, .startConversion,
             .detachScript, .refreshList, .commandUsed, .candidateRemoved, .frontPause, .cancelConversion, .showPanel,
             .hidePanel, .notice, .inputLanguageChanged, .stopVoice, .cancelVoice, .startTranslateMode, .moveCaret:
            return false
        }
    }

    static func isConversationRound(_ refinement: Refinement) -> Bool {
        switch refinement.request {
        case .writing: return true
        case let .command(command, _): return command == .question || command.isAICommand
        }
    }

    static func takesForeground(_ effect: Composer.Effect) -> Bool {
        switch effect {
        case .open, .openLink, .runInTerminal, .continueInClaudeCode, .continueInAgent, .continueInCodex, .continueClaudeSession,
             .launchInTerminal, .openSettings, .openSettingsAt:
            return true
        default:
            return false
        }
    }

    public static func kind(of effect: Composer.Effect) -> String {
        String(String(describing: effect).prefix { $0 != "(" })
    }

    static let secureNotice = "Secure input: the input method is paused, keys go straight in"
    static let untrustedNotice = "Not available in this app (it runs sandboxed)"
    static let backgroundNotice = "Not run: the app isn't in the foreground"

    private func applyIdentity() {
        if let app = peer.app { field.app = app }
        if let process = peer.process { field.process = process }
        let terminal = Self.isTerminal(field.process)
        composer.appTakesKeysAfterInsert = !terminal
        composer.pastesIntoDraft = !terminal
    }

    static let terminals: Set<String> = [
        "windowsterminal.exe", "wt.exe", "openconsole.exe", "conhost.exe", "cmd.exe", "powershell.exe", "pwsh.exe",
        "mintty.exe", "alacritty.exe", "wezterm-gui.exe", "putty.exe", "kitty.exe", "tabby.exe", "hyper.exe",
        "conemu.exe", "conemu64.exe", "windterm.exe", "mobaxterm.exe", "warp.exe",
    ]

    public static func isTerminal(_ process: String) -> Bool { terminals.contains(process.lowercased()) }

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
            var event = KeyEvent(key: key, usage: usage, characters: text, charactersIgnoringModifiers: textIgnoringModifiers,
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
        return ReadKey(key: key, usage: usage, text: wire.text, textIgnoringModifiers: wire.textIgnoringModifiers ?? wire.text,
                       modifiers: modifiers, isRepeat: wire.isRepeat, isDeadKey: wire.isDeadKey)
    }
}

import Foundation
import AllInOneIMECore

public final class FakeHost: @unchecked Sendable {
    public static let patience: TimeInterval = 60

    public private(set) var session: InputSession!

    public var app: String? = "com.example.editor"
    public var terminal = false
    public var secure = false
    public var document = ""
    public var marked = ""
    public var preedit: String { panel?.input.map { $0.prompt + $0.text } ?? "" }
    public var selection: Range<Int>?
    public var clipboard = ClipboardContent.none
    public var clipboardHistory: [ClipboardHistoryItem] = []
    public var clipboardHistoryState = ClipboardHistoryState.recording
    public var passesPasteKey = true
    public var firstClipboardPanel = false
    public var clipboardNow = Date()
    public var clipboardImages: [String: Data] = [:]
    public var clipboardReadsWait = false
    public var clipboardIsNewest = false
    public private(set) var permissionOpened = 0
    public var appTypesKeys = false
    public var tellsNoText = false
    public var passwordField = false
    public var cannotTellPasswordField = false
    public var readsWhatIsWanted = false
    public var accessibilityCaretOffset: ((_ app: String?) -> Int?)?
    public var fieldReadsWait = false
    public var selectionReadsWait = false
    public var caretOffset: Int?
    public var reading: FieldReads?
    public var acceptsText = true
    public var inserted: ((Insertion) -> Void)?

    public struct FieldReads {
        public var context: () -> FieldContext
        public var text: (Range<Int>) -> String?

        public init(context: @escaping () -> FieldContext, text: @escaping (Range<Int>) -> String?) {
            (self.context, self.text) = (context, text)
        }
    }

    public struct Insertion: Equatable, Sendable {
        public var text: String
        public var replaced: String
        public var dropped: Bool
    }

    public private(set) var outputs: [SessionOutput] = []
    public private(set) var panel: PanelModel?
    public private(set) var noticeAlone: String?
    public private(set) var copied: [String] = []
    public private(set) var opened: [String] = []
    public private(set) var openedAgents: [String] = []
    public private(set) var settingsOpened: [SettingsPlace?] = []
    public private(set) var typedOut: [String] = []
    public private(set) var noticesElsewhere: [String] = []
    public private(set) var platformActions: [PlatformAction] = []
    public private(set) var timers: [TimerID] = []
    public private(set) var timerDelays: [TimerID: TimeInterval] = [:]
    public private(set) var ghost: String?
    public private(set) var offer: SessionOffer?
    public private(set) var fieldReads = 0
    public private(set) var passwordFieldReads = 0
    public var caretOffsetReads: [(id: Int, focus: Int)] {
        outputs.compactMap { if case let .readCaretOffset(id, focus) = $0 { (id, focus) } else { nil } }
    }
    public private(set) var conversationReads: [(focus: Int, parts: ConversationRead.Parts)] = []
    public private(set) var replacementsChecked = 0
    private var waitingReads: [SessionEvent] = []

    private let inbox = Locked<[SessionEvent]>(initialState: [])
    private let arrived = DispatchSemaphore(value: 0)
    private let interface: UIText.ScopedInterface
    private var afterKey: [() -> Void] = []
    private var beforeKey: [() -> Void] = []
    private var inKey = false

    public var afterSettings: ((FakeHost) -> Void)?

    public init(services: SessionServices, composer: Composer = Composer()) {
        var services = services
        if let chosen = UIText.scopedInterface?.choice {
            let load = services.loadSettings
            services.loadSettings = {
                var config = load()
                if config.uiLanguage == nil { config.uiLanguage = chosen }
                return config
            }
        }
        let (inbox, arrived) = (inbox, arrived)
        interface = UIText.scopedInterface ?? UIText.ScopedInterface(choice: nil)
        session = UIText.$scopedInterface.withValue(interface) {
            InputSession(composer: composer, services: services, deliver: { event in
                inbox.withLock { $0.append(event) }
                arrived.signal()
            })
        }
    }

    public func inInterface<T>(_ body: () throws -> T) rethrows -> T {
        try UIText.$scopedInterface.withValue(interface, operation: body)
    }

    public var composer: Composer { session.composer }

    public func keepClipboardHistory() {
        session.services.clipboardHistory = ClipboardHistoryServices(
            state: { [unowned self] in clipboardHistoryState }, items: { [unowned self] in clipboardHistory },
            canPassPasteKey: { [unowned self] in passesPasteKey },
            firstShowing: { [unowned self] in
                defer { firstClipboardPanel = false }
                return firstClipboardPanel
            },
            openPermission: { [unowned self] in permissionOpened += 1 }, now: { [unowned self] in clipboardNow },
            imageData: { [unowned self] in clipboardImages[$0] }, imageFile: { [unowned self] in clipboardImageFile($0) },
            clipboardIsNewest: { [unowned self] in clipboardIsNewest })
    }

    private func clipboardImageFile(_ id: String) -> URL? {
        guard let data = clipboardImages[id] else { return nil }
        let file = TestScratch.temporary("fakehost-kept-image-\(UUID().uuidString).png")
        return (try? data.write(to: file)) == nil ? nil : file
    }

    public var imagesPasted: [String] {
        platformActions.compactMap { if case let .pasteImage(id) = $0 { id } else { nil } }
    }

    public var pasteKeysPassed: Int { platformActions.filter { $0 == .passPasteKey }.count }

    public var caret: Int {
        let length = (document as NSString).length
        return selection?.lowerBound ?? caretOffset.map { min(max($0, 0), length) } ?? length
    }

    public var context: FieldContext {
        let text = document as NSString
        let selected = selection.map { text.substring(with: NSRange(location: $0.lowerBound, length: $0.count)) }
        let before: FieldContext.BeforeCaret = selection != nil || caret == 0
            ? .nothing : .text(text.substring(with: NSRange(location: caret - 1, length: 1)))
        let end = selection?.upperBound ?? caret
        return FieldContext(read: .all, secure: secure,
                            selectedRange: selection ?? caret..<caret,
                            selection: selected.map { Composer.Selection(text: $0, range: selection) },
                            beforeCaret: before,
                            text: FieldText(before: text.substring(to: caret), after: text.substring(from: end)),
                            passwordFieldUnknown: cannotTellPasswordField)
    }

    public func context(wantedFor key: KeyEvent) -> FieldContext {
        let full = context
        var told = FieldContext()
        while true {
            let missing = inInterface { session.fieldWants(for: key, given: told) }.subtracting(told.read)
            if missing.isEmpty { return told }
            told.read.formUnion(missing)
            if missing.contains(.secure) { told.secure = full.secure }
            if missing.contains(.selectedRange) { told.selectedRange = full.selectedRange }
            if missing.contains(.selection) { told.selection = full.selection }
            if missing.contains(.beforeCaret) { told.beforeCaret = full.beforeCaret }
            if missing.contains(.text) { told.text = full.text }
            if missing.contains(.passwordField) {
                told.field = FieldInfo(app: app, terminal: terminal, secure: passwordField && !cannotTellPasswordField)
                told.passwordFieldUnknown = cannotTellPasswordField
            }
        }
    }

    public func focus() {
        apply(inInterface { session.handle(.focus(FieldInfo(app: app, terminal: terminal))).outputs })
        apply(inInterface { session.tellBuiltinRenames() })
        afterSettings?(self)
    }

    @discardableResult
    public func press(_ key: KeyEvent) -> Bool {
        answerBeforeKey()
        return press(key, with: readsWhatIsWanted ? context(wantedFor: key) : context)
    }

    @discardableResult
    public func press(_ key: KeyEvent, with context: FieldContext) -> Bool {
        answerBeforeKey()
        inKey = true
        let response = inInterface { session.handle(.key(key, context)) }
        apply(response.outputs)
        inKey = false
        if appTypesKeys, !response.handled, let text = key.printableText { insert(text, replacing: selection) }
        let after = afterKey
        afterKey = []
        after.forEach { $0() }
        return response.handled
    }

    private func answerBeforeKey() {
        let before = beforeKey
        beforeKey = []
        before.forEach { $0() }
    }

    private func tellPasswordField(focus: Int, after: Bool) {
        let told = SessionEvent.passwordField(cannotTellPasswordField ? nil : passwordField, focus: focus)
        if fieldReadsWait {
            waitingReads.append(told)
        } else if after {
            afterKey.append { [weak self] in self?.send(told) }
        } else {
            send(told)
        }
    }

    private func tellBeforeRun(id: Int, focus: Int) {
        let selected = selection.map { !$0.isEmpty } ?? false
        let before = tellsNoText || selected ? nil : (document as NSString).substring(with: NSRange(location: max(caret - 2, 0), length: min(caret, 2)))
        let told = SessionEvent.beforeRun(before, id: id, focus: focus)
        if fieldReadsWait { waitingReads.append(told) } else { send(told) }
    }

    private func tellCaretOffset(id: Int, focus: Int) {
        guard let tell = accessibilityCaretOffset else { return }
        let told = SessionEvent.caretOffset(tell(app), id: id, focus: focus)
        if fieldReadsWait { waitingReads.append(told) } else { send(told) }
    }

    public func type(_ text: String) {
        for character in text {
            press(character == "@" ? FakeHost.at : character == " " ? FakeHost.space : KeyEvent(keyCode: 0, characters: String(character)))
        }
    }

    @discardableResult
    public func modifiers(_ change: ModifierChange) -> Bool {
        let response = inInterface { session.handle(.modifiers(change, context)) }
        apply(response.outputs)
        return response.handled
    }

    public func showNotice(_ text: String) {
        apply(inInterface { session.showNotice(text) })
    }

    public func showAgentResult(_ result: AgentResult) {
        apply(inInterface { session.showAgentResult(result) })
    }

    public func hideAgentResult() {
        apply(inInterface { session.hideAgentResult() })
    }

    public func releaseKeptDraft() {
        apply(inInterface { session.releaseKeptDraft() })
    }

    public func userAway() {
        apply(inInterface { session.userAway() })
    }

    public func fieldTold(_ ticket: FieldTicket?) {
        apply(inInterface { session.fieldTold(ticket) })
    }

    public func send(_ event: SessionEvent) {
        if case .key = event { answerBeforeKey() }
        apply(inInterface { session.handle(event).outputs })
        if case .configChanged = event { afterSettings?(self) }
    }

    @discardableResult
    public func settle(timeout: TimeInterval = FakeHost.patience, until condition: () -> Bool) -> Bool {
        let deadline = Date().addingTimeInterval(timeout)
        while true {
            let events = inbox.withLock { events -> [SessionEvent] in
                defer { events = [] }
                return events
            }
            for event in events { send(event) }
            if condition() { return true }
            if Date() >= deadline { return false }
            _ = arrived.wait(timeout: .now() + 0.01)
        }
    }

    @discardableResult
    public func settled(within timeout: TimeInterval = FakeHost.patience, until condition: () -> Bool) async -> Bool {
        let deadline = Date().addingTimeInterval(timeout)
        while true {
            if settle(timeout: 0, until: condition) { return true }
            if Date() >= deadline || Task.isCancelled { return false }
            try? await Task.sleep(for: .milliseconds(10))
        }
    }

    @discardableResult
    public func waitForAnswer(timeout: TimeInterval = FakeHost.patience, where matches: (SessionEvent) -> Bool) -> Bool {
        let deadline = Date().addingTimeInterval(timeout)
        while !inbox.withLock({ $0.contains(where: matches) }) {
            if Date() >= deadline { return false }
            _ = arrived.wait(timeout: .now() + 0.01)
        }
        return true
    }

    public func answerFieldReads() {
        let reads = waitingReads
        waitingReads = []
        for read in reads { send(read) }
    }

    public func selectionReadsGiveUp() {
        let reads = waitingReads.compactMap { if case let .selection(_, id) = $0 { id } else { nil } }
        waitingReads.removeAll { if case .selection = $0 { true } else { false } }
        for id in reads { send(.selection(nil, id: id)) }
    }

    public var selectionReads: [Int] {
        outputs.compactMap { if case let .readSelection(id) = $0 { id } else { nil } }
    }

    public func fireTimers() {
        let fired = timers
        timers = []
        for timer in fired { send(.timer(timer)) }
    }

    public func fireTimers(where matches: (TimerID) -> Bool) {
        let fired = timers.filter(matches)
        timers.removeAll(where: matches)
        for timer in fired { send(.timer(timer)) }
    }

    private func apply(_ outputs: [SessionOutput]) {
        self.outputs += outputs
        var check: ReplacementCheck?
        for output in outputs {
            switch output {
            case let .commit(text):
                insert(text, replacing: selection)
            case let .commitAfterKey(text):
                afterKey.append { [weak self] in self?.insert(text, replacing: nil) }
            case let .checkNextReplace(next):
                check = next
            case .rowByKey, .rowsTookKey:
                break
            case let .replace(text, range):
                if let next = check, let range {
                    replacementsChecked += 1
                    next.apply(text, range: range, read: { self.reading?.text($0) ?? self.read($0) }, replace: { insert($0, replacing: $1) }, insert: { insert($0, replacing: selection) })
                } else {
                    insert(text, replacing: range ?? selection)
                }
                check = nil
            case let .typeOut(text):
                typedOut.append(text)
                insert(text, replacing: nil)
            case .moveCaret:
                break
            case let .panel(model):
                panel = model
                noticeAlone = nil
            case let .notice(text):
                noticeAlone = text
            case let .noticeElsewhere(text, _, _):
                noticesElsewhere.append(text)
            case let .open(item):
                opened.append(item)
            case let .openAgent(id):
                openedAgents.append(id)
            case let .openSettings(topic):
                settingsOpened.append(topic)
            case let .copy(text):
                copied.append(text)
            case let .readClipboard(id):
                let content = clipboard
                if clipboardReadsWait {
                    waitingReads.append(.clipboard(content, id: id))
                } else {
                    afterKey.append { [weak self] in self?.send(.clipboard(content, id: id)) }
                }
            case .keyboardLayout:
                break
            case let .startTimer(id, seconds):
                timers.append(id)
                timerDelays[id] = seconds
            case let .readField(id, focus):
                fieldReads += 1
                var read = reading?.context() ?? context
                if tellsNoText { read.text = nil }
                if passwordField, !cannotTellPasswordField { read.field = FieldInfo(app: app, terminal: terminal, secure: true) }
                let told = SessionEvent.field(read, id: id, focus: focus)
                if fieldReadsWait { waitingReads.append(told) } else { send(told) }
            case let .readPasswordField(focus):
                passwordFieldReads += 1
                guard inKey else {
                    beforeKey.append { [weak self] in self?.tellPasswordField(focus: focus, after: false) }
                    continue
                }
                tellPasswordField(focus: focus, after: true)
            case let .readBeforeRun(id, focus):
                if inKey { afterKey.append { [weak self] in self?.tellBeforeRun(id: id, focus: focus) } } else { tellBeforeRun(id: id, focus: focus) }
            case let .readCaretOffset(id, focus):
                if inKey {
                    afterKey.append { [weak self] in self?.tellCaretOffset(id: id, focus: focus) }
                } else {
                    beforeKey.append { [weak self] in self?.tellCaretOffset(id: id, focus: focus) }
                }
            case let .readSelection(id):
                let told = SessionEvent.selection((reading?.context() ?? context).selection, id: id)
                if selectionReadsWait { waitingReads.append(told) } else { afterKey.append { [weak self] in self?.send(told) } }
            case let .ghost(text):
                ghost = text
            case let .offer(shown):
                offer = shown
            case let .readConversation(focus, parts):
                conversationReads.append((focus, parts))
            case let .platform(action):
                platformActions.append(action)
            }
        }
    }

    public func read(_ range: Range<Int>) -> String? {
        let text = document as NSString
        guard range.lowerBound >= 0, range.upperBound <= text.length else { return nil }
        return text.substring(with: NSRange(location: range.lowerBound, length: range.count))
    }

    private func insert(_ text: String, replacing range: Range<Int>?) {
        let current = document as NSString
        let start = min(max(range?.lowerBound ?? caret, 0), current.length)
        let end = min(max(range?.upperBound ?? caret, start), current.length)
        let replaced = current.substring(with: NSRange(location: start, length: end - start))
        guard acceptsText else {
            inserted?(Insertion(text: text, replaced: replaced, dropped: true))
            return
        }
        document = current.replacingCharacters(in: NSRange(location: start, length: end - start), with: text)
        selection = nil
        if caretOffset != nil { caretOffset = start + (text as NSString).length }
        inserted?(Insertion(text: text, replaced: replaced, dropped: false))
    }

    public static let at = KeyEvent(keyCode: 0x13, characters: "@", charactersIgnoringModifiers: "@", modifiers: .shift)
    public static let tab = KeyEvent(keyCode: VirtualKey.tab, characters: "\t")
    public static let enter = KeyEvent(keyCode: VirtualKey.returnKey, characters: "\r")
    public static let space = KeyEvent(keyCode: VirtualKey.space, characters: " ")
    public static let escape = KeyEvent(keyCode: VirtualKey.escape, characters: "\u{1B}")
    public static let controlV = KeyEvent(keyCode: 0x09, characters: "\u{16}", charactersIgnoringModifiers: "v", modifiers: .control)
    public static let down = KeyEvent(keyCode: VirtualKey.down, characters: "\u{F701}")
    public static let up = KeyEvent(keyCode: VirtualKey.up, characters: "\u{F700}")
    public static let right = KeyEvent(keyCode: VirtualKey.right, characters: "\u{F703}")
    public static let shiftDown = KeyEvent(keyCode: VirtualKey.down, characters: "\u{F701}", modifiers: .shift)
    public static let shiftUp = KeyEvent(keyCode: VirtualKey.up, characters: "\u{F700}", modifiers: .shift)
}

import Foundation

public enum SessionEvent: Sendable {
    case key(KeyEvent, FieldContext)
    case modifiers(ModifierChange, FieldContext)
    case focus(FieldInfo)
    case blur
    case commit
    case cancel
    case pointerDown
    case pick(Int)
    case scroll(Int)
    case delete(Int)
    case handoff(Int)
    case openSettings
    case placeCaret(Int)
    case selectText(ChatTextSelection?)
    case clipboard(ClipboardContent, id: Int)
    case clipboardHistoryChanged
    case field(FieldContext, id: Int, focus: Int? = nil)
    case passwordField(Bool?, focus: Int)
    case beforeRun(String?, id: Int, focus: Int)
    case caretOffset(Int?, id: Int, focus: Int)
    case textPutInWithoutKey
    case conversation(ConversationRead, focus: Int)
    case selection(Composer.Selection?, id: Int)
    case task(TaskID, TaskUpdate)
    case timer(TimerID)
    case voice(VoiceUpdate)
    case configChanged
    case ghostNotShown(String)
    case close
}

public struct SessionResponse: Equatable, Sendable {
    public var handled: Bool
    public var outputs: [SessionOutput]

    public init(handled: Bool = true, outputs: [SessionOutput] = []) {
        self.handled = handled
        self.outputs = outputs
    }
}

public enum SessionOutput: Equatable, Sendable {
    case commit(String)
    case commitAfterKey(String)
    case replace(String, range: Range<Int>?)
    case checkNextReplace(ReplacementCheck)
    case rowByKey
    case rowsTookKey
    case typeOut(String)
    case moveCaret(back: Int, after: String?)
    case panel(PanelModel?)
    case notice(String)
    case noticeElsewhere(String, long: Bool, endingHere: String?)
    case open(String)
    case openAgent(String)
    case openSettings(SettingsPlace?)
    case copy(String)
    case readClipboard(id: Int)
    case keyboardLayout
    case startTimer(TimerID, after: TimeInterval)
    case readField(id: Int, focus: Int)
    case readPasswordField(focus: Int)
    case readBeforeRun(id: Int, focus: Int)
    case readCaretOffset(id: Int, focus: Int)
    case readConversation(focus: Int, parts: ConversationRead.Parts)
    case readSelection(id: Int)
    case ghost(String?)
    case offer(SessionOffer?)
    case platform(PlatformAction)
}

public struct SessionOffer: Equatable, Sendable {
    public enum Kind: Equatable, Sendable { case reminder }

    public var kind: Kind
    public var text: String

    public init(kind: Kind, text: String) {
        self.kind = kind
        self.text = text
    }
}

public struct ReplacementCheck: Equatable, Sendable {
    public var expected: String
    public var otherwise: String

    public init(expected: String, otherwise: String) {
        self.expected = expected
        self.otherwise = otherwise
    }

    @discardableResult
    public func apply(
        _ text: String, range: Range<Int>, read: (Range<Int>) -> String?, replace: (String, Range<Int>) -> Void,
        insert: (String) -> Void
    ) -> Bool {
        guard read(range) == expected else {
            if !otherwise.isEmpty { insert(otherwise) }
            return false
        }
        replace(text, range)
        return true
    }
}

public enum PlatformAction: Equatable, Sendable {
    case startVoice(id: Int, language: Language)
    case stopVoice(id: Int)
    case cancelVoice(id: Int)
    case passPasteKey
    case pasteImage(id: String)
    case copyWeekStatsImage
    case lockKeyboard
    case reportPicture(ReportPicture)
    case setCapsLock(Bool)
}

public enum ReportPicture: Equatable, Sendable {
    case keepPanel
    case copy(panel: Bool)
}

public enum VoiceUpdate: Equatable, Sendable {
    case text(String, id: Int)
    case finished(String, id: Int)
    case failed(String, id: Int)
}

public enum TimerID: Hashable, Sendable {
    case notice(Int)
    case voiceHold(Int)
    case voiceSilence(Int)
    case voiceLimit(Int)
    case autocomplete(Int)
    case autocompleteKeys(Int)
    case suggestions(SuggestionsTimer)
    case autoLanguage(Int)
    case reportDraft(Int)
    case switchHint(Int)
    case oneAtPause(Int)
}

public enum SuggestionsTimer: Hashable, Sendable {
    case holdHint(Int)
    case hold(Int)
    case query(Int)
    case refresh(Int)
    case words(Int)
}

public struct ModifierChange: Equatable, Sendable {
    public var key: Key
    public var modifiers: Modifiers
    public var timestamp: TimeInterval
    public var late: TimeInterval

    public init(key: Key, modifiers: Modifiers, timestamp: TimeInterval, late: TimeInterval = 0) {
        self.key = key
        self.modifiers = modifiers
        self.timestamp = timestamp
        self.late = late
    }
}

public struct FieldInfo: Equatable, Sendable {
    public var app: String?
    public var terminal: Bool
    public var secure: Bool
    public var keepsNothing = false
    public var holdsPasswords = false
    public var offersText = true

    public init(app: String? = nil, terminal: Bool = false, secure: Bool = false) {
        self.app = app
        self.terminal = terminal
        self.secure = secure
    }

    public var textStaysHere: Bool { staysUnread || keepsNothing }

    public var staysUnread: Bool { terminal || holdsPasswords || PasswordManagers.contains(app) }

    public var tellsNoField: Bool { app.map { Self.appsTellingNoField.contains($0.lowercased()) } ?? false }

    static let appsTellingNoField: Set<String> = ["com.tencent.xinwechat"]

    public var chromiumBrowser: Bool { app.map(ChromiumBrowsers.contains) ?? false }

    func isSameField(as other: FieldInfo) -> Bool { app == other.app && terminal == other.terminal }
}

public struct FieldContext: Equatable, Sendable {
    public struct Parts: OptionSet, Hashable, Sendable {
        public let rawValue: Int
        public init(rawValue: Int) { self.rawValue = rawValue }
        public static let secure = Parts(rawValue: 1 << 0)
        public static let selectedRange = Parts(rawValue: 1 << 2)
        public static let selection = Parts(rawValue: 1 << 3)
        public static let beforeCaret = Parts(rawValue: 1 << 4)
        public static let text = Parts(rawValue: 1 << 5)
        public static let passwordField = Parts(rawValue: 1 << 6)
        public static let all: Parts = [.secure, .selectedRange, .selection, .beforeCaret, .text, .passwordField]
    }

    public enum BeforeCaret: Equatable, Sendable {
        case unknown
        case nothing
        case text(String)
    }

    public var read: Parts
    public var field: FieldInfo?
    public var secure: Bool
    public var selectedRange: Range<Int>?
    public var selection: Composer.Selection?
    public var beforeCaret: BeforeCaret
    public var text: FieldText?
    public var passwordFieldUnknown: Bool
    public var selectionFollows: Bool
    public var passwordFieldFollows = false

    public init(
        read: Parts = [], field: FieldInfo? = nil, secure: Bool = false,
        selectedRange: Range<Int>? = nil, selection: Composer.Selection? = nil, beforeCaret: BeforeCaret = .unknown,
        text: FieldText? = nil, passwordFieldUnknown: Bool = false
    ) {
        self.read = read
        self.field = field
        self.secure = secure
        self.selectedRange = selectedRange
        self.selection = selection
        self.beforeCaret = beforeCaret
        self.text = text
        self.passwordFieldUnknown = passwordFieldUnknown
        selectionFollows = false
    }
}

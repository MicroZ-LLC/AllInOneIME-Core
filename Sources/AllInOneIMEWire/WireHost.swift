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
    func clipboardVersion() -> UInt32?
    func pasteImage(id: String, paste: Int, in session: ComposerSession)
    func readKeptImage(id: String, paste: Int, in session: ComposerSession)
    func runsWhatIsTyped(_ session: ComposerSession) -> Bool
    func usesSelection(_ session: ComposerSession) -> Bool
    func offersClipboardList(in session: ComposerSession) -> Bool
    func pressPaste(in session: ComposerSession) -> Bool
    func pastesWithAnotherKey(_ session: ComposerSession) -> Bool
    func pastesLines(in session: ComposerSession) -> Bool
    func pasteLines(_ text: String, in session: ComposerSession)
    func ghostChanged(in session: ComposerSession)
    func worded(_ notice: String, in session: ComposerSession) -> String
    var shiftHold: ShiftHoldProbe { get }
    func holdingShiftTranslates(in session: ComposerSession) -> Bool
    func shiftHeld(_ due: TranslateMode.ShiftHold.Due, in session: ComposerSession)
    func shiftHoldEnded(in session: ComposerSession)
    func translateSession(in session: ComposerSession) -> TranslateMode.Session?
    func typedWhileTranslating(in session: ComposerSession)
    var learnedHabits: LearnedStore? { get }
    var typingConfig: Config { get }
    func learningField(in session: ComposerSession) -> FieldInfo?
    var conversationSalt: Data? { get }
    func readConversation(in session: ComposerSession, _ done: @escaping @Sendable (ConversationRead) -> Void)
    func typedInEnglish(_ words: [String], in session: ComposerSession)
    func endNotice(in session: ComposerSession)
    func followed(in session: ComposerSession)
    var keptResults: KeptResultStore? { get }
    func resultSaid(in session: ComposerSession) -> KeptResult.Said
    func resultReopened(_ said: KeptResult.Said, in session: ComposerSession)
    var voiceKey: VoiceKeyProbe { get }
    func later(_ seconds: TimeInterval, _ work: @escaping @Sendable () -> Void)
    func commandUsed(_ name: String, among effects: [Composer.Effect], in session: ComposerSession)
    func typed(_ text: String, in session: ComposerSession)
    func pasted(in session: ComposerSession)
    func canTurnCapsLockOff(for session: ComposerSession) -> Bool
    func turnCapsLockOff(for session: ComposerSession)
    func frenchLayout(in session: ComposerSession) -> TypingLayout?
    var reportTrace: ReportTraceRecorder? { get }
}

extension WireHost {
    public func caretMoved(in session: ComposerSession) {}
    public func frenchLayout(in session: ComposerSession) -> TypingLayout? { nil }
    public var reportTrace: ReportTraceRecorder? { nil }
    public func ownsForeground(_ peer: WirePeer) -> Bool { true }
    public func sessionClosed(_ session: ComposerSession) {}
    public func sessionFocused(_ session: ComposerSession) {}
    public func fieldChanged(in session: ComposerSession) {}
    public func fieldLeft(in session: ComposerSession) {}
    public func readClipboardList(id: Int, in session: ComposerSession) {}
    public func clipboardVersion() -> UInt32? { nil }
    public func pasteImage(id: String, paste: Int, in session: ComposerSession) {}
    public func readKeptImage(id: String, paste: Int, in session: ComposerSession) {
        session.feed { $0.pasted(ClipboardContent.none, id: paste) }
    }
    public func offersClipboardList(in session: ComposerSession) -> Bool { true }
    public func pressPaste(in session: ComposerSession) -> Bool { false }
    public func pastesWithAnotherKey(_ session: ComposerSession) -> Bool { false }
    public func runsWhatIsTyped(_ session: ComposerSession) -> Bool { ComposerSession.isTerminal(session.field.process) }
    public func usesSelection(_ session: ComposerSession) -> Bool { true }
    public func pastesLines(in session: ComposerSession) -> Bool { false }
    public func pasteLines(_ text: String, in session: ComposerSession) {}
    public func ghostChanged(in session: ComposerSession) {}
    public func worded(_ notice: String, in session: ComposerSession) -> String { notice }
    public var shiftHold: ShiftHoldProbe { ShiftHoldProbe() }
    public func holdingShiftTranslates(in session: ComposerSession) -> Bool { false }
    public func shiftHeld(_ due: TranslateMode.ShiftHold.Due, in session: ComposerSession) {}
    public func shiftHoldEnded(in session: ComposerSession) {}
    public func translateSession(in session: ComposerSession) -> TranslateMode.Session? { nil }
    public func typedWhileTranslating(in session: ComposerSession) {}
    public var learnedHabits: LearnedStore? { nil }
    public var typingConfig: Config { .default }
    public func learningField(in session: ComposerSession) -> FieldInfo? { nil }
    public var conversationSalt: Data? { nil }
    public func readConversation(in session: ComposerSession, _ done: @escaping @Sendable (ConversationRead) -> Void) {
        done(ConversationRead())
    }
    public func typedInEnglish(_ words: [String], in session: ComposerSession) {}
    public func endNotice(in session: ComposerSession) {}
    public func followed(in session: ComposerSession) {}
    public var keptResults: KeptResultStore? { nil }
    public func resultSaid(in session: ComposerSession) -> KeptResult.Said { KeptResult.Said() }
    public func resultReopened(_ said: KeptResult.Said, in session: ComposerSession) {}
    public var voiceKey: VoiceKeyProbe { VoiceKeyProbe() }
    public func later(_ seconds: TimeInterval, _ work: @escaping @Sendable () -> Void) { SystemClock().after(seconds, work) }
    public func commandUsed(_ name: String, among effects: [Composer.Effect], in session: ComposerSession) {}
    public func typed(_ text: String, in session: ComposerSession) {}
    public func pasted(in session: ComposerSession) {}
    public func canTurnCapsLockOff(for session: ComposerSession) -> Bool { false }
    public func turnCapsLockOff(for session: ComposerSession) {}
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

    public init(
        pid: UInt32? = nil, process: String? = nil, app: String? = nil, integrity: Integrity = .untrusted,
        appContainer: Bool = false
    ) {
        self.pid = pid
        self.process = process
        self.app = app
        self.integrity = integrity
        self.appContainer = appContainer
    }

    public var trusted: Bool { integrity >= .medium && !appContainer }
}

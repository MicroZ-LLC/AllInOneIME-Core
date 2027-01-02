import AllInOneIMECore
import Foundation

public protocol WireHost: AnyObject, Sendable {
    func services(for session: ComposerSession) -> SessionServices
    func takes(_ effect: Composer.Effect, in session: ComposerSession) -> Bool
    func perform(_ output: SessionOutput, in session: ComposerSession)
    func panel(shown: Bool, in session: ComposerSession)
    func ghostChanged(in session: ComposerSession)
    func caretMoved(in session: ComposerSession)
    func ownsForeground(_ peer: WirePeer) -> Bool
    func sessionFocused(_ session: ComposerSession)
    func inputKept(for session: ComposerSession) -> Input?
    func sessionClosed(_ session: ComposerSession)
    func fieldChanged(in session: ComposerSession)
    func fieldLeft(in session: ComposerSession)
    func passwordFieldFocused()
    func readClipboard(id: Int, in session: ComposerSession)
    func clipboardVersion() -> UInt32?
    func pasteImage(id: String, paste: Int, in session: ComposerSession)
    func pressPaste(in session: ComposerSession) -> Bool
    func pastesWithAnotherKey(_ session: ComposerSession) -> Bool
    func runsWhatIsTyped(_ session: ComposerSession) -> Bool
    func pastesLines(in session: ComposerSession) -> Bool
    func pasteLines(_ text: String, in session: ComposerSession)
    func readConversation(
        in session: ComposerSession, parts: ConversationRead.Parts, _ done: @escaping @Sendable (ConversationRead) -> Void)
    func worded(_ notice: String, in session: ComposerSession) -> String
    var heldKeys: HeldKeyProbe { get }
    func translateSession(in session: ComposerSession) -> TranslateMode.Session?
    func typedWhileTranslating(in session: ComposerSession)
    func later(_ seconds: TimeInterval, _ work: @escaping @Sendable () -> Void)
    func canTurnCapsLockOff(for session: ComposerSession) -> Bool
    func turnCapsLockOff(for session: ComposerSession)
    func frenchLayout(in session: ComposerSession) -> TypingLayout?
}

extension WireHost {
    public func services(for session: ComposerSession) -> SessionServices { SessionServices() }
    public func takes(_ effect: Composer.Effect, in session: ComposerSession) -> Bool { false }
    public func ghostChanged(in session: ComposerSession) {}
    public func caretMoved(in session: ComposerSession) {}
    public func ownsForeground(_ peer: WirePeer) -> Bool { true }
    public func sessionFocused(_ session: ComposerSession) {}
    public func inputKept(for session: ComposerSession) -> Input? { nil }
    public func sessionClosed(_ session: ComposerSession) {}
    public func fieldChanged(in session: ComposerSession) {}
    public func fieldLeft(in session: ComposerSession) {}
    public func passwordFieldFocused() {}
    public func readClipboard(id: Int, in session: ComposerSession) { session.clipboardRead(.none, id: id) }
    public func clipboardVersion() -> UInt32? { nil }
    public func pasteImage(id: String, paste: Int, in session: ComposerSession) {}
    public func pressPaste(in session: ComposerSession) -> Bool { false }
    public func pastesWithAnotherKey(_ session: ComposerSession) -> Bool { false }
    public func runsWhatIsTyped(_ session: ComposerSession) -> Bool { ComposerSession.isTerminal(session.field.process) }
    public func pastesLines(in session: ComposerSession) -> Bool { false }
    public func pasteLines(_ text: String, in session: ComposerSession) {}
    public func readConversation(
        in session: ComposerSession, parts: ConversationRead.Parts, _ done: @escaping @Sendable (ConversationRead) -> Void
    ) {
        done(ConversationRead())
    }
    public func worded(_ notice: String, in session: ComposerSession) -> String { notice }
    public var heldKeys: HeldKeyProbe { HeldKeyProbe() }
    public func translateSession(in session: ComposerSession) -> TranslateMode.Session? { nil }
    public func typedWhileTranslating(in session: ComposerSession) {}
    public func later(_ seconds: TimeInterval, _ work: @escaping @Sendable () -> Void) { SystemClock().after(seconds, work) }
    public func canTurnCapsLockOff(for session: ComposerSession) -> Bool { false }
    public func turnCapsLockOff(for session: ComposerSession) {}
    public func frenchLayout(in session: ComposerSession) -> TypingLayout? { nil }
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

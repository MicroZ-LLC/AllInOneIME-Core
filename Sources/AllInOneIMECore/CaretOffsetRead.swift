import Foundation

/// The read of how many characters are before the caret that a host's own Accessibility tells, in a host whose input client
/// may still tell text no longer there (`SessionServices.staleAfterBackspace`). It is asked off the key's path
/// (`SessionOutput.readCaretOffset`) and the answer is used only while it is current: it answers the last ask, for the
/// field that has the focus, no key was handled after the ask but the one using it, and no mouse button was used since that
/// the session did not hear as an event. Nothing here waits for the shell.
public struct CaretOffsetRead: Equatable, Sendable {
    /// The reads asked so far, the last one's id, and what it was asked in: the focus, the keys handled by then, the time.
    private var reads = 0
    private var id: Int?
    private var focus = 0
    private var keysAtAsk = 0
    private var askedAt: TimeInterval = 0
    /// The ask was for a click the session heard of: its own button, still coming up, moved nothing (`clickLetGo`).
    private var letGo: TimeInterval = 0
    /// The keys handled so far.
    private var keys = 0
    /// What the last ask was answered, once it was: nil when it wasn't, or the shell couldn't tell.
    private var told: Int?

    /// A key or modifier change told since the focus that secure input is off (`FieldContext.secure`): the only word the
    /// session has of it between keys, where the shell's `SessionServices.secureInputActive` says nothing.
    public var secureOff = false

    public init() {}

    /// A key came.
    public mutating func keyCame() { keys += 1 }

    /// A read is asked now, in the field of `focus` (`click`: for a click heard of): its id. What an earlier ask was answered
    /// is gone.
    public mutating func ask(focus: Int, at time: TimeInterval, click: Bool = false) -> Int {
        reads += 1
        (id, told, self.focus, keysAtAsk, askedAt) = (reads, nil, focus, keys, time)
        letGo = click ? LastTyped.clickLetGo : 0
        return reads
    }

    /// The shell's answer to the read `id` in the field of `focus`: kept for the last ask only, and only while no key was
    /// handled since (the magic key that uses it comes after it).
    public mutating func answer(_ offset: Int?, id: Int, focus: Int) {
        guard id == self.id, focus == self.focus, keys == keysAtAsk else { return }
        told = offset
    }

    /// What the answer says, where it is current for the key being handled: the field of `focus` has the focus still, no
    /// other key was handled since the ask, and no mouse button was used since it (`moved`, asked with the seconds since;
    /// the click the ask was for aside, as `LastTyped.endRun` does).
    public func current(focus: Int, now: TimeInterval, moved: (TimeInterval) -> Bool) -> Int? {
        let since = now - askedAt - letGo
        guard let told, focus == self.focus, keys <= keysAtAsk + 1, !(since > 0 && moved(since)) else { return nil }
        return told
    }
}

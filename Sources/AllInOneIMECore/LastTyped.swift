import Foundation

/// The last character the user typed straight into the text field: a key the input method let through that types one,
/// or one whose character went in with what the input method inserted for it (a terminal gets "@x" in one piece). A
/// terminal tells nothing of its text, so this is how an "@" right after a word ("ssh user@host") is known there
/// (`Composer.characterBeforeCaret`). Not known after any other key (an arrow, ⏎, a shortcut), nor in another text field.
/// Text the input method put in for a key or a click (a pick, pinyin as typed, a clipboard history row, a suggestion's
/// row, a result) is in the same `run` as the characters typed (`putIn`), each marked as typed or put in: where the field
/// tells nothing, only what was typed after the last text put in counts (`character`; the owner's rule, 2026-12-02), and
/// the last character put in is `insertedCharacter`, kept until what forgets the rest (for the magic key, which opens the
/// list only at the start). Text put in outside a key (a draft as typed, dictation) is only that: Code's word held, though,
/// is what was typed (`typedIn`).
/// ⌫ alone, gone on to the app, takes the last one out again: the one before it is the last (`run`), and what it took out
/// is kept (`deleted`) for a field that hasn't caught up (`InputSession.characterBeforeTrigger`), as is what was before the
/// first one (`beforeRun`), where ⌫ takes them all out again.
public struct LastTyped: Equatable, Sendable {
    public private(set) var character: Character?
    /// The last character of `run` (typed straight in, or put in by the input method: `putIn`): what is before the caret
    /// as far as the memory knows, `character` where that was typed.
    public var runEnd: Character? { run.last?.character }
    /// A character of the run, and whether it was typed straight in (else the input method put it in): where the field
    /// tells nothing, only what was typed after the last text put in is known to ⌫ (the owner's rule, 2026-12-02).
    private struct Item: Equatable, Sendable {
        var character: Character
        var typed: Bool
    }
    /// The characters typed straight in or put in one after another (the newest `runLimit` of them): what ⌫ goes back
    /// through. `character` is the last where that was typed.
    private var run: [Item] = []
    /// What ⌫ took out of `run` since the last character went in, in the order taken (the newest `runLimit`).
    private var taken: [Item] = []
    /// The characters of `taken`: a field that still tells one of these before the caret tells where its caret was before
    /// the ⌫ (Microsoft Teams's web view does). Empty after any other key.
    public var deleted: [Character] { taken.map(\.character) }
    /// The character before `run`'s first one, where it is known (`.some(nil)`: nothing there, the start): what the field
    /// told before the caret with the key that started it (a character typed with nothing typed followed before it), else
    /// the last one the input method put in right before it (`insertedCharacter`), else the answer to the read made once
    /// that key was answered (`awaitBeforeRun`, `toldBeforeRun`); one `run` let go of past `runLimit`. Where ⌫ took the
    /// whole run out again, the caret is back after it. Nil: not known (nothing told, the read not answered before the
    /// next key, a field that may still be behind an earlier ⌫: `behindUnseen`); forgotten as `character` is.
    public private(set) var beforeRun: Character??
    /// `beforeRun` is the one `run` let go of past `runLimit`: only the newest are kept, so where the field tells nothing
    /// before the caret, what is before the run ⌫ took out again isn't known (`beforeTakenOutRun`).
    private var beforeRunLetGo = false
    /// ⌫ took characters out (`deleted`) and what came next forgot them (an arrow, ⌫ on the emptied run) before a run
    /// started again: a field that hasn't caught up with the ⌫ still tells where its caret was before it, so what it
    /// tells for the next run's start, with its first key or after it, isn't believed. Kept across `forget`; over once a
    /// run starts.
    private var behindUnseen = false
    /// The key just answered started a run with nothing known before it, in a field not behind a ⌫ (`awaitBeforeRun`).
    private var runStartUnknown = false
    /// The read of what is before the caret was asked once with nothing in the run (`awaitBeforeRun(composing:)`).
    private var caretAsked = false
    /// The read of what is before the run just started (`awaitBeforeRun`), by its id, while its answer may still come in
    /// time: until the next key, or what forgets the run. Nil: none awaited. And the reads asked so far.
    private var beforeRunAwaited: Int?
    private var beforeRunReads = 0
    /// The app whose field the record is of while the focus is away from it (`blurred`): over with the next key, or once
    /// the focus is back (`focused`); any other forgetting forgets it too, but a click (`pointed`).
    private var away: String?
    /// `focused` brought the record kept for the focus back, at `restoredAt`: mouse buttons used while away were heard and
    /// left (`pointed`), so the next key's `endRun` counts only the ones more than `clickLetGo` after the return (the
    /// returning click's own button-up comes just after it); nothing else is forgotten but
    /// by a later event.
    private var restored = false
    private var restoredAt: TimeInterval = 0
    /// A click kept `taken` (`pointed`, a stale host only) and nothing went in since: the run typed next starts afresh, as
    /// after any forgetting; `beforeRun` stays what `InputSession.believed` may use until then.
    public private(set) var keptByClick = false
    /// When the read of what is before the caret was asked with nothing in the run (`awaitBeforeRun`): its answer and what
    /// it set are dropped where a mouse button was used since (`dropRead`).
    private var readAskedAt: TimeInterval?
    /// When a paste (V with ⌘ or ⌃, ⇧ or ⌥ too) went on to the app after the last forgetting, and nothing the session saw
    /// came since: the app may have put text in that a host's Accessibility has not caught up with. For 0.5 s after it
    /// (`pasteJustSeen`) an answer of 0 there is not believed for the magic key (`InputSession.characterBeforeTrigger`).
    /// Other shortcuts (⌘⌫, ⌘X, ⌃U) do not count: they empty the box. Kept through the next characters typed or put in
    /// (`extend`: a paste, "a", ⌫ is still within the lag); over with any real forgetting (a ⌫ past the record, a click,
    /// another field, another passed-on key that typed nothing) and with its 0.5 s expiry.
    public private(set) var pastedAt: TimeInterval?
    /// Whether the paste (`pastedAt`) was at most 0.5 s before `now` (`ProcessInfo.systemUptime`).
    public func pasteJustSeen(now: TimeInterval) -> Bool { pastedAt.map { now - $0 <= Self.pasteWindow } ?? false }
    public static let pasteWindow: TimeInterval = 0.5
    /// `beforeRun` is text the session itself put in outside a run (dictation, a result typed out: `committed`; a row's
    /// text: `forget(after:)`; a selection replaced), or text a paste put in (`pastedAt` when the run started): the
    /// field's Accessibility may not tell it yet, so it never decides on its own (`InputSession.beforeRunDecides`).
    public private(set) var beforeRunIsSessionText = false
    /// The session put text in outside a run since the last forgetting, and no run has started after it yet: the next
    /// run's `beforeRun` is that text (`beforeRunIsSessionText`).
    private var sessionTextBefore = false
    /// What a stale host's Accessibility told of the caret, asked off the key's path (`SessionOutput.readCaretOffset`). Kept
    /// across every forgetting: a click forgets the record the very ask it makes is for.
    public var caretOffsetRead = CaretOffsetRead()
    /// The most characters `run` and `deleted` keep.
    public static let runLimit = 64
    /// The field's last ASCII digit, including one committed by the input method for a different key.
    public private(set) var fieldCharacter: Character?
    /// The last character the input method itself put in (a candidate picked with a key or a click, a voice result, its
    /// punctuation, a row), while nothing came after it: where the field can't tell the character before the caret, the
    /// magic key goes by it (`InputSession.characterBeforeTrigger`). Not after a key typed straight in (that is
    /// `character`); forgotten as `character` is.
    public private(set) var insertedCharacter: Character?
    /// When it was typed (`ProcessInfo.systemUptime`): a click since may have moved the caret.
    public private(set) var time: TimeInterval = 0 { didSet { ownClick = 0 } }
    /// How long after `time` a mouse button used was the click that put it in (`clicked`), none of the field's: 0 but
    /// for a candidate's row clicked.
    public private(set) var ownClick: TimeInterval = 0

    /// How long a click on a candidate's row may take to let its button go: the row picks on the button's down, and the
    /// system tells only when a button was last used.
    public static let clickLetGo: TimeInterval = 1

    public init() {}

    /// `key` was answered: it went on to the app (`passedOn`), and `inserted` is the text the input method put in during
    /// it (nil: none), before the key's own character where that goes on too (a list left with Space). A committed digit is
    /// kept even when a candidate key did not itself type that digit. `told`: what the field told before the caret with the
    /// key, before it went in (`beforeRun`, where it starts a run). `staleHost`: the field is known to be behind a ⌫
    /// (`SessionServices.staleAfterBackspace`): one ⌫ more than the run goes on being behind it.
    public mutating func answered(_ key: KeyEvent, passedOn: Bool, inserted: String?, at time: TimeInterval,
                                  told: FieldContext.BeforeCaret = .unknown, staleHost: Bool = false) {
        runStartUnknown = false
        if passedOn || inserted != nil { beforeRunAwaited = nil }
        let typed = key.printableText
        if passedOn, Self.deletesBackward(key) {
            // The last one is out again; nothing is left to take: nothing is known, as after any such key, but where the
            // run started at the field's start: a ⌫ there takes nothing, the start is still what is known.
            if run.isEmpty, !taken.isEmpty, staleHost, beforeRun == nil || beforeRun == .some(nil) { return }
            guard let out = run.popLast() else { return forget() }
            taken = Array((taken + [out]).suffix(Self.runLimit))
            // What the memory says where the field doesn't (`character`, `insertedCharacter`): only after ⌫ took typed
            // characters, as today; one that reached into what was put in leaves nothing known there.
            let clean = !taken.contains { !$0.typed }, last = run.last
            character = clean && last?.typed == true ? last?.character : nil
            fieldCharacter = character.flatMap { Self.asciiDigit(String($0)) }
            insertedCharacter = clean && last?.typed == false ? last?.character : nil
            self.time = time
        } else if passedOn {
            guard let typed, !typed.isEmpty else {
                // A paste (⌘V, ⌃V) may have changed the field with text the session did not see.
                let paste = !key.modifiers.intersection([.command, .control]).isEmpty
                    && key.charactersIgnoringModifiers.lowercased() == "v"
                if paste { pasted(at: time) } else { forget(); self.time = time }
                return
            }
            // What the input method put in first (a list left with Space) is before it; the key's character after.
            if let inserted, !inserted.isEmpty { extend(Array(inserted.suffix(Self.runLimit + 1)), typedLast: false, at: time, told: told) }
            extend(Array(typed), typedLast: true, at: time, told: told)
            (fieldCharacter, insertedCharacter) = (Self.asciiDigit(typed), nil)
        } else if let inserted {
            // Ending with the key's own character it is typed (a terminal gets "@x" in one piece): the last typed.
            putIn(inserted, typed: typed.map { inserted.hasSuffix($0) } ?? false, at: time, told: told)
        }
        // Taken by the input method with nothing inserted (a move in the list, Tab, Esc): the field is as it was.
    }

    public mutating func pasted(at time: TimeInterval) {
        forget()
        pastedAt = time
        caretOffsetRead.pasteSeen(at: time)
        self.time = time
    }

    /// Text the input method put in for a key or a click (a pick, pinyin as typed, a clipboard history row, a suggestion's row):
    /// before the caret as characters typed straight in are, in the same `run`, so ⌫ goes back through it one character at
    /// a time. `told`: what the field told before the caret with the key, before the text went in.
    public mutating func putIn(_ text: String, typed: Bool = false, at time: TimeInterval, told: FieldContext.BeforeCaret = .unknown) {
        guard !text.isEmpty else { return }
        extend(Array(text.suffix(Self.runLimit + 1)), typedLast: typed, at: time, told: told)
        (fieldCharacter, insertedCharacter) = (Self.asciiDigit(text), text.last)
    }

    /// `chars` went in after what the run holds: the run is theirs too (its newest `runLimit`). Where it starts a run,
    /// what is before the caret now (`beforeCaret`); one let go of past `runLimit` is.
    private mutating func extend(_ chars: [Character], typedLast: Bool, at time: TimeInterval, told: FieldContext.BeforeCaret) {
        if keptByClick {
            (taken, beforeRun, beforeRunLetGo, keptByClick, behindUnseen, beforeRunIsSessionText) = ([], nil, false, false, true, false)
        }
        let starts = startsRun, all = run + chars.enumerated().map { Item(character: $1, typed: typedLast && $0 == chars.count - 1) }
        let letGo = all.count - Self.runLimit
        if letGo > 0 {
            (beforeRun, beforeRunLetGo) = (.some(all[letGo - 1].character), true)
        } else if starts {
            (beforeRun, beforeRunLetGo) = (beforeCaret(told), false)
        }
        if starts { (beforeRunIsSessionText, sessionTextBefore) = (sessionTextBefore || pastedAt != nil, false) }
        (beforeRunAwaited, caretAsked) = (nil, false)
        (runStartUnknown, behindUnseen) = (starts && beforeRun == nil && !behindUnseen && chars.count == 1, behindUnseen && !starts)
        run = Array(all.suffix(Self.runLimit))
        (character, self.time, taken) = (typedLast ? run.last?.character : nil, time, [])
    }

    /// Whether a character typed now starts a run: nothing typed is followed, nor did ⌫ take a run out since (the caret
    /// is then back where that one started: `beforeRun` is still what is before it).
    private var startsRun: Bool { run.isEmpty && taken.isEmpty }

    /// Where ⌫ took the whole run out again (the caret back where it started), what was before it as far as the memory
    /// knows (`beforeRun`; `.some(nil)`: nothing, the start): what is before the caret where the field tells nothing
    /// (`InputSession.characterBeforeTrigger`). Nil where no run was taken out, or that isn't known: nor is one let go of
    /// past `runLimit` (`beforeRunLetGo`).
    public var beforeTakenOutRun: Character?? {
        run.isEmpty && !taken.isEmpty && !beforeRunLetGo && !taken.contains { !$0.typed } ? beforeRun : nil
    }

    /// What is right before the caret as far as the memory knows, before a character goes in, the field having told
    /// `told` with its key (`.some(nil)`: nothing, the start; nil: not known): the last one typed; where ⌫ took the
    /// whole run out, what was before it (`beforeRun`); else what the field told, unless it may still be behind an
    /// earlier ⌫ (`behindUnseen`); else the last the input method put in.
    private func beforeCaret(_ told: FieldContext.BeforeCaret) -> Character?? {
        if let character { return character }
        if !taken.isEmpty { return beforeRun }
        if run.isEmpty, let beforeRun { return beforeRun }  // read before anything went in (`toldBeforeRun`)
        if !behindUnseen, let told = Self.character(told) { return told }
        return insertedCharacter.map { .some($0) }
    }

    /// A key came: an answer to the read of what is before the run (`beforeRunAwaited`) may tell the field after it, and
    /// isn't taken from now on. Not where nothing is in the run yet: the keys taken with nothing put in change no field.
    public mutating func keyCame() {
        caretOffsetRead.keyCame()
        if !run.isEmpty { beforeRunAwaited = nil }
        if away != nil { forget() }  // a key typed in another app's field: the record is not coming back
    }

    /// The focus left the field of `app`: where the app's field keeps telling what a ⌫ took out (`keeping`), the record is
    /// kept (`away`) for the focus coming back to the same app with no key in between, with or without another app's
    /// field in between (Microsoft Teams, owner 2026-12-18). Else it is forgotten, as is another field's.
    public mutating func blurred(app: String?, keeping: Bool) {
        guard away == nil else { return }  // another app's field has the record kept for the one before it
        if keeping, app != nil { away = app } else { forget() }
    }

    /// A field of `app` took the focus: the record kept for it comes back; one kept for another app waits on; with none
    /// kept, another field's start is clean, as ever.
    public mutating func focused(app: String?, at time: TimeInterval) {
        guard away != nil else {
            // Another field: what a ⌫ in the one before taught of a field behind it is of that field only (`behindUnseen`).
            forget()
            return behindUnseen = false
        }
        if away == app { (away, restored, restoredAt) = (nil, true, time) }
    }

    /// A key is about to be handled, and a mouse button was used since the run's last character went in (`moved`: whether
    /// one was in the last seconds, at `now`; the click that put it in aside, `ownClick`) with no event the session heard
    /// of: the caret may be elsewhere, so the run is over as it is for a click heard of (`pointed`): the next key goes by
    /// what the field tells, not by the old run's end (`staleHost`: as `pointed` keeps what ⌫ took out of a run it took out
    /// whole, a click back into a stale host's box being the same click). Where the record came back with the focus, only a click after the
    /// return counts: the ones made while away were heard and left (`restored`), and the button-up of the click that brought the focus back
    /// (within `clickLetGo` of the return, not heard as an event) is not "a click after the return". Nothing is ended where the run is empty (a record kept after a click
    /// for a field behind a ⌫ is `pointed`'s: `keptByClick`; a run ⌫ took out whole is ended as any other).
    public mutating func endRun(moved: (TimeInterval) -> Bool, now: TimeInterval, staleHost: Bool = false) {
        let since = now - max(time + ownClick, restored ? restoredAt + Self.clickLetGo : 0)
        restored = false
        guard !run.isEmpty || (!taken.isEmpty && !keptByClick), away == nil, since > 0, moved(since) else { return }
        pointed(staleHost: staleHost)
    }

    /// A mouse button went down: the record is forgotten, as is any other field's, but in a field known to stay behind a ⌫
    /// (`staleHost`) what ⌫ took out of a run it took out whole is kept, with what was before it (`beforeRun`, for
    /// `InputSession.believed` only: the click may have moved the caret, so the next run starts afresh, `keptByClick`): the
    /// field keeps telling that text for a while after the click (Microsoft Teams, owner 2026-12-18), and
    /// `InputSession.behind` holds it against the field. Nothing taken out, nothing is kept. A record kept for the focus
    /// coming back (`away`) is not the click's to forget: the click is on its way back.
    public mutating func pointed(staleHost: Bool) {
        guard away == nil else { return }
        let (out, before, letGo, own) = (taken, beforeRun, beforeRunLetGo, beforeRunIsSessionText)
        let whole = run.isEmpty
        forget()
        guard staleHost, whole, !out.isEmpty else { return }
        (taken, beforeRun, beforeRunLetGo, keptByClick, beforeRunIsSessionText) = (out, before, letGo, true, own)
    }

    /// Whether ⌫ took out text the input method put in (not only characters typed): what the field tells then of a
    /// character ⌫ took out isn't known to be wrong where the record knows nothing of what is really there.
    public var tookPutIn: Bool { taken.contains { !$0.typed } }

    /// The read of what is before the caret asked with nothing in the run, and a mouse button used since (`moved`: whether
    /// one was in the last seconds, at `now`): the caret may be elsewhere, its answer and what it set are dropped.
    public mutating func dropRead(moved: (TimeInterval) -> Bool, now: TimeInterval) {
        guard let asked = readAskedAt, run.isEmpty, taken.isEmpty, now > asked, moved(now - asked) else { return }
        (readAskedAt, beforeRunAwaited, beforeRun) = (nil, nil, nil)
    }

    /// The id of the read of what is before the run the key just answered started (the read made once it is answered, off
    /// its path: `InputSession.askBeforeRun`), awaited from now on; nil where none is wanted: no run started, what is
    /// before it is known, or the field may still be behind an earlier ⌫ (`behindUnseen`).
    /// Also with nothing in the run, the field unchanged and nothing known before the caret, once, where `composing` (the
    /// input method took the key to compose, or opened clipboard history): what it later puts in starts the run there.
    public mutating func awaitBeforeRun(composing: Bool = false, at time: TimeInterval = 0) -> Int? {
        let caret = composing && run.isEmpty && taken.isEmpty && beforeRun == nil && !behindUnseen && !caretAsked
            && beforeRunAwaited == nil
        guard runStartUnknown || caret else { return nil }
        (runStartUnknown, caretAsked, beforeRunReads) = (false, caret, beforeRunReads + 1)
        if caret { readAskedAt = time }
        beforeRunAwaited = beforeRunReads
        return beforeRunReads
    }

    /// The answer to the read `id` (`awaitBeforeRun`): `text`, what the field had right before the caret (two characters at
    /// most; nil: not read). Taken while it is awaited (nothing forgotten, nothing put in since). With nothing in the run it
    /// is what the field had before anything went in: its last character is what is before the run that starts later
    /// (nothing: the start). Else it was read once the run's first key was answered, that key's own character the last:
    /// where it ends with the run's first character and the run is still that one, what is before that is before the run.
    /// Else what is before the run stays unknown.
    public mutating func toldBeforeRun(_ text: String?, id: Int) {
        guard id == beforeRunAwaited else { return }
        beforeRunAwaited = nil
        guard let text else { return }
        if run.isEmpty, taken.isEmpty { return beforeRun = .some(text.last) }  // read with nothing in it: right before the caret
        guard let first = run.first?.character, run.count == 1, character == first, text.last == first else { return }
        beforeRun = .some(text.dropLast().last)
    }

    /// The character `told` says is before the caret (`.some(nil)`: nothing, the start); nil where it doesn't say.
    private static func character(_ told: FieldContext.BeforeCaret) -> Character?? {
        switch told {
        case .unknown: return nil
        case .nothing: return .some(nil)
        case let .text(text): return .some(text.last)
        }
    }

    /// What the input method just put in (`committed`) came from a click on a candidate's row: it is the character before
    /// the caret as one picked with a key is (owner, 2026-12-03); the click's own button, down before the pick and up
    /// after it, moved no caret (`clickLetGo`), only one used after that may have.
    public mutating func clicked() { ownClick = Self.clickLetGo }

    /// The input method inserted text outside a key (a click on a result, dictation, after a key), or another text field.
    /// What ⌫ took out is forgotten too, not that the field may still be behind it (`behindUnseen`).
    /// `sessionText`: the session itself put text in that the caller does not follow as a run (`beforeRunIsSessionText`).
    public mutating func forget(sessionText: Bool = false) {
        // A record kept for another app (`away`) taught nothing of the field the focus is in now (`behindUnseen`).
        let ownLesson = away == nil
        restored = false
        (character, fieldCharacter, insertedCharacter, beforeRun, beforeRunAwaited, away) = (nil, nil, nil, nil, nil, nil)
        (readAskedAt, keptByClick, pastedAt) = (nil, false, nil)
        (beforeRunIsSessionText, sessionTextBefore) = (false, sessionText)
        (behindUnseen, runStartUnknown, caretAsked) = (ownLesson && (behindUnseen || !taken.isEmpty), false, false)
        (run, taken) = ([], [])
    }

    /// Whether `key` is ⌫ alone (Caps Lock aside): the key that takes out the character before the caret, one a time.
    /// Not ⌥⌫ or ⌘⌫ (a word, a line), nor ⌦.
    public static func deletesBackward(_ key: KeyEvent) -> Bool {
        key.key == .backspace && key.modifiers.subtracting(.capsLock).isEmpty
    }

    /// Text the input method put in that is followed no further (a suggestion's row): as `forget`, its last character
    /// kept as `insertedCharacter`.
    public mutating func forget(after text: String, at time: TimeInterval) {
        forget(sessionText: true)
        (insertedCharacter, self.time) = (text.last, time)
    }

    /// Text inserted without a pass-through key: no word being typed; its last character an ASCII digit for digit
    /// punctuation, and as `insertedCharacter`.
    public mutating func committed(_ text: String, at time: TimeInterval) {
        (character, fieldCharacter, insertedCharacter, self.time) = (nil, Self.asciiDigit(text), text.last, time)
        (run, taken, beforeRun, beforeRunAwaited, runStartUnknown, caretAsked) = ([], [], nil, nil, false, false)
        (readAskedAt, keptByClick) = (nil, false)
        (beforeRunIsSessionText, sessionTextBefore) = (false, true)
    }

    private static func asciiDigit(_ text: String?) -> Character? {
        guard let last = text?.last, last >= "0", last <= "9" else { return nil }
        return last
    }

    /// What the user typed went in at `time` without the key that typed it: Code's word held in the panel, put in as
    /// typed (→ or Esc on its rows, decision 33). Its last character is the last one typed.
    public mutating func typedIn(_ text: String, at time: TimeInterval) {
        guard let last = text.last else { return }
        (character, fieldCharacter, insertedCharacter, self.time) = (last, Self.asciiDigit(text), last, time)
        (run, taken, beforeRun) = ([Item(character: last, typed: true)], [], text.dropLast().last.map { .some($0) })
        (beforeRunAwaited, runStartUnknown, beforeRunLetGo, caretAsked, keptByClick) = (nil, false, false, false, false)
        (beforeRunIsSessionText, sessionTextBefore) = (true, false)
    }
}

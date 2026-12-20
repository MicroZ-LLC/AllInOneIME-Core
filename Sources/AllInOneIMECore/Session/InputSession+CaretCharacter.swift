import Foundation

extension InputSession {
    /// What `.` `,` `:` read of the field: the selection's range and the character before the caret (one substring call:
    /// never the text around it, which a field that tells no length reads in many calls, each a wait on a slow app);
    /// only the caret's range in a terminal or password manager, where the field's text stays in the app.
    func digitPunctuationWants(for key: KeyEvent, context: FieldContext) -> FieldContext.Parts {
        guard composer.input == .language(.chinese), !composer.isComposing,
              [".", ",", ":"].contains(key.printableText ?? ""), !(context.field ?? field).secure else { return [] }
        return (context.field ?? field).textStaysHere ? [.selectedRange] : [.selectedRange, .beforeCaret]
    }

    /// Before `event` is handled: an answer to the read of what is before the run (`askBeforeRun`) is too late from now on
    /// (`LastTyped.keyCame`). A selection the key works on: nothing is known. A key that goes on to the app and types
    /// nothing forgets in its answer (`LastTyped.answered`); one the input method takes, with nothing put in, leaves what
    /// is known as it was: the field didn't change.
    func lastTypedBeforeKey(_ context: FieldContext) {
        lastTyped.keyCame()
        dropStaleRead()
        // A click only the system told of (no event) ends the old run before this key extends it and renews its time. Only
        // the button is asked where the shell can tell it from the wheel, else the pointer (`caretMayHaveMoved`), and only
        // with a run to end (a key asks nothing of the pointer where no rows may show: SuggestionsSessionTests).
        lastTyped.endRun(moved: { services.buttonUsedWithin?($0) ?? caretMayHaveMoved(within: $0) },
                         now: ProcessInfo.processInfo.systemUptime, staleHost: services.staleAfterBackspace(currentField.app))
        if context.selectedRange?.isEmpty == false { lastTyped.forget() }
    }

    /// A mouse button used since the read of what is before the caret was asked (`LastTyped.dropRead`): its answer, or what
    /// it set, isn't what is before the caret now.
    func dropStaleRead() {
        let now = ProcessInfo.processInfo.systemUptime
        lastTyped.dropRead(moved: { caretMayHaveMoved(within: $0) }, now: now)
    }

    /// `text` the input method put in for the key being handled, or a click (`byKey`: not): the memory takes it as a run,
    /// with what the field told before the caret with the key. The click's own button moved no caret
    /// (`LastTyped.clicked`).
    func lastTypedPutIn(_ text: String, byKey: Bool) {
        lastTyped.putIn(text, at: ProcessInfo.processInfo.systemUptime, told: toldBeforeCaretNow())
        if !byKey { lastTyped.clicked() }
    }

    /// A row picked with a click (`SessionEvent.pick`) that clipboard history's or suggestions' rows took, or `@`'s one that
    /// says why it can't: what it put in is in the run (`lastTypedPutIn`); where it put nothing in, the field may have
    /// changed (an image pasted by the app): nothing is known.
    func rowPicked(_ row: Int) -> Bool {
        dropStaleRead()
        let was = lastTyped
        guard clipboardPick(row) || suggestionsPick(row) || oneAtSaidWhy(row) else { return false }
        if lastTyped == was { lastTyped.forget() }
        return true
    }

    /// Before clipboard history's keys (`clipboardBeforeKey`): the key ⌃V that just opened its list changed no field, what
    /// is before the caret is read as it is for a composition (`askBeforeRun`); text put in goes in the run
    /// (`lastTypedPutIn`); a key the list keeps for itself (↑↓, its filter) leaves the field as it was; any other key may
    /// have changed the field (the app's own paste, an image row's) or moved the caret: nothing is known, as on
    /// release-0.7.9.
    func clipboardTakesKey(_ event: KeyEvent, _ context: FieldContext) -> Bool? {
        let (was, shown, reading) = (lastTyped, clipboard.shown, clipboard.reading != nil)
        guard let taken = clipboardBeforeKey(event, context) else { return nil }
        if !shown, !reading, clipboard.reading != nil {
            askBeforeRun(composing: true)
        } else if lastTyped == was, !(taken && shown && clipboard.shown) {
            lastTyped.forget()
        }
        return taken
    }

    /// What the field told before the caret with the key being handled, as the memory decides it where the field is behind
    /// a ⌫ (`behind`): what was typed, the run's last character, else what was before the run (`.nothing`: the start;
    /// `.unknown`: not known).
    private func toldBeforeCaretNow() -> FieldContext.BeforeCaret {
        var told = keyContext.map(toldBeforeCaret) ?? .unknown
        if case let .text(text) = told, behind(text.last) {
            let before: Character?? = lastTyped.runEnd.map { .some($0) } ?? lastTyped.beforeRun
            told = before.map { $0.map { .text(String($0)) } ?? .nothing } ?? .unknown
        }
        return told
    }

    /// `effects`, the answer to the key being handled, done (`perform`). Returned: what the field told before the caret
    /// with the key (`toldBeforeCaret`), as the memory decides it before they put anything in (a commit forgets what ⌫
    /// took out): where the field is behind a ⌫ (`behind`), what was typed, the run's last character, else what was
    /// before the run (`.nothing`: the start; `.unknown`: not known). What a run they start goes by (`lastTypedAnswered`):
    /// the ASCII "." the input method puts in after "1 ␣ ⌫" comes after the "1", not the space the field still tells.
    func performAnswer(_ effects: [Composer.Effect]) -> FieldContext.BeforeCaret {
        let told = toldBeforeCaretNow()
        performKeepingMemory(effects)
        return told
    }

    /// `effects` done, what they commit not forgotten as `perform` has it (`LastTyped.committed`): the memory takes it as put
    /// in for a key or a click (`LastTyped.putIn`), told by the caller. The other effects that put text in or move the
    /// caret forget as they did.
    private func performKeepingMemory(_ effects: [Composer.Effect]) {
        let before = lastTyped
        perform(effects)
        let commits = effects.contains { if case .commit = $0 { true } else { false } }
        let others = effects.contains {
            switch $0 {
            case .commitAfterKey, .typeOut, .replaceSelection, .moveCaret: true
            default: false
            }
        }
        if commits && !others { lastTyped = before }
    }

    /// `key` answered with `response`: what it typed or the input method put in with it is the last typed
    /// (`LastTyped.answered`, with `told`, what the field told before the caret for it as the memory decided it before
    /// the key's answer was done: `performAnswer`), unless a snippet's caret went back into it (its `{cursor}`): nothing
    /// of the character before the caret is known then. Where it started a run with nothing known before it, that is read
    /// now (`askBeforeRun`).
    func lastTypedAnswered(_ key: KeyEvent, _ response: Composer.Response, told: FieldContext.BeforeCaret) {
        let put = response.effects.compactMap { if case let .commit(text) = $0 { intoField(text) } else { nil } }
        let inserted = put.isEmpty ? nil : put.joined()
        lastTyped.answered(key, passedOn: !response.handled, inserted: inserted, at: ProcessInfo.processInfo.systemUptime,
                           told: told, staleHost: services.staleAfterBackspace(currentField.app))
        if response.effects.contains(where: { if case .moveCaret = $0 { true } else { false } }) { lastTyped.forget() }
        askBeforeRun(composing: response.handled && inserted == nil && composer.isComposing)
        if !response.handled, inserted == nil, key.printableText == nil { askCaretOffset() }  // a key the app took that typed nothing
    }

    func passPasteKeyToApp() {
        emit(.platform(.passPasteKey))
        lastTyped.pasted(at: ProcessInfo.processInfo.systemUptime)
    }

    /// What is before the run of characters typed straight in that the key just answered started, where neither the
    /// field told it with the key nor the memory knows it (`LastTyped.awaitBeforeRun`: should ⌫ take the whole run out
    /// again, the magic key and digit punctuation go by it, `believed`). Read off the key's path once it is answered, as
    /// whether the field is a password field is (`askPasswordField`): the shell reads the two characters before the caret,
    /// the run's first one in the field by then (`SessionOutput.readBeforeRun`). No key waits for it, and its answer
    /// counts only before the next key (`beforeRunRead`): without it the keys do what they did before it was read. Only
    /// in a field known to be no password field (`fieldToldNone`), never where the field's text stays here (a terminal, a
    /// password manager).
    func askBeforeRun(composing: Bool = false) {
        guard !fieldTextStaysHere, fieldToldNone, let id = lastTyped.awaitBeforeRun(composing: composing, at: ProcessInfo.processInfo.systemUptime) else { return }
        emit(.readBeforeRun(id: id, focus: fieldSession))
    }

    /// The shell's answer to `readBeforeRun` `id` (`SessionEvent.beforeRun`; `text` nil: not read): taken where the field
    /// it was asked in has the focus still, is still known to be no password field (`fieldToldNone`), and no key came
    /// since (`LastTyped.toldBeforeRun`).
    func beforeRunRead(_ text: String?, id: Int, focus: Int) {
        guard focus == fieldSession, fieldToldNone else { return }
        dropStaleRead()
        lastTyped.toldBeforeRun(text, id: id)
    }

    /// Whether the field is told to be no password field (`PasswordField.no`), secure input off: what the read of what is
    /// before a run goes by (`askBeforeRun`). Never one the shell couldn't tell, in WeChat too: the exception a command's
    /// reads have in an app that tells no field (`fieldMayNotBeRead`) is not this read's (the maintainer, 2026-12-18).
    private var fieldToldNone: Bool { passwordField == .no && !secureInputActive() }

    /// What `context` tells before the caret, where it tells it of the caret alone: not with a selection, nor where it
    /// wasn't read or the field's text stays here.
    private func toldBeforeCaret(_ context: FieldContext) -> FieldContext.BeforeCaret {
        guard context.read.contains(.beforeCaret), !(context.field ?? field).textStaysHere,
              context.selectedRange?.isEmpty != false else { return .unknown }
        return context.beforeCaret
    }

    /// A candidate's row clicked (`SessionEvent.pick`): what it puts in is the character before the caret, as for one
    /// picked with a key (`LastTyped.clicked`); nothing put in (a part picked, pinyin left): nothing known.
    func pickClicked(_ choice: Int) {
        let effects = composer.pickClicked(choice)
        let told = toldBeforeCaretNow()
        performKeepingMemory(effects)
        let put = effects.compactMap { if case let .commit(text) = $0 { intoField(text) } else { nil } }
        if put.isEmpty { return lastTyped.forget() }
        lastTyped.putIn(put.joined(), at: ProcessInfo.processInfo.systemUptime, told: told)
        lastTyped.clicked()
    }

    /// `effects`, done before the key being handled goes on (what a recording heard, put in as the key ends it): what they
    /// put in is before the caret for the key, which the field told before it went in (`characterBeforeTrigger`).
    func performBeforeKey(_ effects: [Composer.Effect]) {
        perform(effects)
        let put = effects.last { if case .commit = $0 { true } else { false } }
        guard case let .commit(text)? = put, let last = text.last, keyContext != nil else { return }
        keyContext?.read.insert(.beforeCaret)
        keyContext?.beforeCaret = .text(String(last))
    }

    /// The character before the caret for the key being handled: digit punctuation's, or the magic key's
    /// (`characterBeforeTrigger`).
    func characterBeforeCaret() -> Character? {
        keyContext.flatMap { characterBeforeCaret(in: $0, key: keyBeingHandled) }
    }

    /// The character before the caret where `key`, digit punctuation or the magic key, is typed (nil: none, or not
    /// known).
    func characterBeforeCaret(in context: FieldContext, key: KeyEvent?) -> Character? {
        if [".", ",", ":"].contains(key?.printableText ?? "") {
            return characterBeforeDigitPunctuation(in: context)
        }
        return characterBeforeTrigger(in: context)
    }

    /// What is before the caret for the magic key, which opens the command list only at the start
    /// (`Composer.magicKeyAtStart`): nothing where the field tells a selection (the command works on it); what the field
    /// says, whoever typed it (nothing there: the start); where it says nothing (not read, the read failed, a terminal, a
    /// password manager), what the session knows: the key typed straight in last; where ⌫ took the whole run out again,
    /// what was before it where that is known (`LastTyped.beforeTakenOutRun`: nothing, the start); else the last text the
    /// input method put in (`LastTyped.insertedCharacter`: a candidate picked with a key or a click, pinyin put in as
    /// typed, punctuation). Nil where none of these is known either: the list opens, as at the start. What the field
    /// says isn't believed where it is a character ⌫ took out since the last one typed: the memory decides (`believed`).
    /// The host's Accessibility is asked (the answer 0 means the box is empty) only where the field's character is
    /// believed as it is, or what was before the run decides (`beforeRunDecides`), and never
    ///   - for a character the session itself put in (`putInBySession`);
    ///   - within 0.5 s of a paste the app took (`LastTyped.pasteJustSeen`, for both conditions: its Accessibility may not
    ///     have caught up with the pasted text; other shortcuts such as ⌘⌫ do not count);
    ///   - for what was before the run where that is text the session put in itself, or a paste did
    ///     (`LastTyped.beforeRunIsSessionText`).
    private func characterBeforeTrigger(in context: FieldContext) -> Character? {
        if context.selectedRange?.isEmpty == false { return nil }
        guard !(context.field ?? field).textStaysHere, context.read.contains(.beforeCaret) else { return rememberedBeforeTrigger() }
        switch context.beforeCaret {
        case .unknown: return rememberedBeforeTrigger()
        case .nothing: return nil
        case let .text(before):
            let believed = believed(before.last, unknown: nil)
            if let last = before.last, believed == last, !last.isNewline,
               !putInBySession(last), !pasteJustSeen, emptyByAccessibility() { return nil }
            if let believed, believed != before.last, !believed.isNewline, !pasteJustSeen, beforeRunDecides(believed),
               emptyByAccessibility() { return nil }
            logClickedBack(told: before.last, believed: believed)
            return believed
        }
    }

    /// Whether the app took a paste in the last 0.5 s (`LastTyped.pasteJustSeen`).
    private var pasteJustSeen: Bool { lastTyped.pasteJustSeen(now: ProcessInfo.processInfo.systemUptime) }

    /// Whether `last`, the character before the caret, is text the session itself put in or typed through, and the caret
    /// has not moved since: the typed run's end, or `LastTyped.insertedCharacter` (dictation the key ended, a result, a
    /// draft put in as typed; kept across a ⌫ only while that character is still left of the run). It is there, whatever
    /// the field still tells, so Accessibility is not asked.
    private func putInBySession(_ last: Character) -> Bool {
        (lastTyped.runEnd == last || lastTyped.insertedCharacter == last) && !caretMovedSinceTyped
    }

    /// Whether `believed` is what was before the run (`LastTyped.beforeRun`), which decides because the field tells a
    /// character ⌫ took out: in a stale host that character was itself copied from the stale field when the run started, so
    /// it is not known to be real (Teams: a typed word taken out again in an emptied box). Nothing typed or put in is left
    /// in the run (`LastTyped.runEnd`). Not where `beforeRun` was itself copied from text the session put in, or a paste
    /// (`LastTyped.beforeRunIsSessionText`): that text is really there, whatever Accessibility says.
    private func beforeRunDecides(_ believed: Character) -> Bool {
        guard services.staleAfterBackspace(currentField.app), lastTyped.runEnd == nil, !lastTyped.beforeRunIsSessionText,
              case let .some(before)? = lastTyped.beforeRun else { return false }
        return before == believed
    }

    /// Whether the host's Accessibility tells nothing is before the caret, where the field's text can't be believed: a host
    /// known to stay behind a ⌫ (`SessionServices.staleAfterBackspace`) and the magic key going by the field's character
    /// (no memory decides it and the session did not put that character in: `putInBySession`; or what was before the run
    /// decides: `beforeRunDecides`). Only an answer of 0 that is still current counts (`CaretOffsetRead.current`, asked
    /// off the key's path: `askCaretOffset`); any other number, none, or one that is stale: the field's character stands,
    /// the mid-line rule as before. A mouse button is asked as `LastTyped.endRun` does (where the shell tells buttons, the wheel
    /// does not drop the answer; where it does not, any pointer use does). Nothing here waits or calls the shell.
    private func emptyByAccessibility() -> Bool {
        guard services.staleAfterBackspace(currentField.app) else { return false }
        return lastTyped.caretOffsetRead.current(focus: fieldSession, now: ProcessInfo.processInfo.systemUptime,
                                                 moved: { services.buttonUsedWithin?($0) ?? caretMayHaveMoved(within: $0) }) == 0
    }

    /// Where a click kept what ⌫ took out (`LastTyped.keptByClick`), whether the magic key went by the memory (no text).
    private func logClickedBack(told: Character?, believed: Character?) {
        guard lastTyped.keptByClick, services.staleAfterBackspace(currentField.app) else { return }
        let tookOut = told.map { lastTyped.deleted.contains($0) } ?? false
        log.notice("magic key after a click: told a character taken out \(tookOut), mouse used since \(caretMovedSinceTyped), memory decided \(believed != told) (\(lastTyped.deleted.count) taken out)")
    }

    /// What the session knows is before the caret for the magic key where the field says nothing (`characterBeforeTrigger`).
    private func rememberedBeforeTrigger() -> Character? {
        remembered(lastTyped.character) ?? remembered(lastTyped.beforeTakenOutRun ?? lastTyped.insertedCharacter)
    }

    /// What is before the caret for `.` `,` `:`: as for the magic key (a selection: nothing; what the field says, the
    /// memory deciding where it tells a character ⌫ took out: `believed`; where it says nothing and ⌫ took the whole run
    /// out again, what was before it where that is known: `LastTyped.beforeTakenOutRun`), else the field's last ASCII
    /// digit the session knows (`LastTyped.fieldCharacter`).
    private func characterBeforeDigitPunctuation(in context: FieldContext) -> Character? {
        if context.selectedRange?.isEmpty == false { return nil }
        if context.read.contains(.beforeCaret), context.beforeCaret == .nothing { return nil }
        if !(context.field ?? field).textStaysHere, context.read.contains(.text), let text = context.text {
            return believed(text.before.last, unknown: text.before.last)
        }
        if !(context.field ?? field).textStaysHere, case let .text(before) = context.beforeCaret,
           context.read.contains(.beforeCaret) { return believed(before.last, unknown: before.last) }
        return remembered(lastTyped.beforeTakenOutRun ?? lastTyped.fieldCharacter)
    }

    /// `told`, what the field tells before the caret, unless the field is behind a ⌫ (`behind`). What was typed is
    /// believed then: the run's last character, or where ⌫ took the whole run out, what was before it where that is
    /// known (`LastTyped.beforeRun`: text already there, a line's start, nothing: the start); where it isn't (its read
    /// not answered in time, `askBeforeRun`), `unknown`: what the key did before that was known (the magic key: nil, the
    /// list opens; digit punctuation: what the field tells). The same for the magic key and digit punctuation, in every
    /// field.
    private func believed(_ told: Character?, unknown: Character?) -> Character? {
        guard behind(told) else { return told }
        if let character = lastTyped.runEnd { return character }
        if let before = lastTyped.beforeRun { return before }
        // The record knows nothing of what is really there. Where ⌫ reached text the input method put in, the field decides,
        // but in an app known to stay behind a ⌫ (`SessionServices.staleAfterBackspace`); a run only typed straight in is
        // as release-0.7.9 had it.
        guard lastTyped.tookPutIn else { return unknown }
        return services.staleAfterBackspace(currentField.app) ? unknown : told
    }

    /// Whether the field, telling `told` before the caret, is behind a ⌫: `told` is a character ⌫ took out since the last
    /// one typed (`LastTyped.deleted`), not the one the run still ends with (Microsoft Teams's web view tells its caret
    /// where it was before the ⌫, 2.5 s later too: measured 2026-12-17). Not where the caret may have moved since
    /// (`caretMovedSinceTyped`): it is then somewhere the keys don't tell, and the field decides; but not in an app known to
    /// stay behind a ⌫ (`SessionServices.staleAfterBackspace`), which tells a character ⌫ took out also after a click
    /// back into it (`LastTyped.pointed` kept it): a click moved no caret in text that isn't there. Limit: the field is read
    /// for ONE character before the caret, so a click into other real text ending in a character ⌫ took out opens the list.
    private func behind(_ told: Character?) -> Bool {
        guard let told else { return false }
        guard lastTyped.deleted.contains(told), lastTyped.runEnd != told else { return false }
        return services.staleAfterBackspace(currentField.app) || !caretMovedSinceTyped
    }

    /// `character`, unless the caret may have moved since it was typed or put in: a mouse button or the wheel used since,
    /// but for the click that put it in (`LastTyped.clicked`).
    private func remembered(_ character: Character?) -> Character? { caretMovedSinceTyped ? nil : character }

    /// Whether a mouse button or the wheel was used since the last key the memory knows (`LastTyped.time`), but for
    /// the click that put the last text in (`LastTyped.clicked`).
    private var caretMovedSinceTyped: Bool {
        let since = ProcessInfo.processInfo.systemUptime - lastTyped.time - lastTyped.ownClick
        return since > 0 && caretMayHaveMoved(within: since)
    }
}

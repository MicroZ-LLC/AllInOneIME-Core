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

    /// What `key` reads of the field for the character before the caret: digit punctuation's (`digitPunctuationWants`),
    /// and the character before the caret where the key may start a run of characters typed straight in
    /// (`runStartWants`).
    func caretCharacterWants(for key: KeyEvent, context: FieldContext) -> FieldContext.Parts {
        digitPunctuationWants(for: key, context: context).union(runStartWants(for: key, context: context))
    }

    /// The character before the caret where `key` may start a run of characters typed straight in
    /// (`LastTyped.startsRun`): what is before the run, where ⌫ takes it all out again and a field that hasn't caught up
    /// tells one it took out (`LastTyped.beforeRun`). One read of a character, once a run, nothing composed: any key
    /// in English input or with Caps Lock on; in any other input only a digit or a space, what goes straight in there
    /// (a letter goes to the engine, punctuation is its own). None in a password field, nor where the field's text stays
    /// here (a terminal, a password manager).
    private func runStartWants(for key: KeyEvent, context: FieldContext) -> FieldContext.Parts {
        let current = context.field ?? field
        guard lastTyped.startsRun, let typed = key.printableText, !typed.isEmpty, !composer.isComposing,
              !current.secure, !current.textStaysHere else { return [] }
        let straightIn = composer.input == .language(.english) || key.modifiers.contains(.capsLock)
            || typed.allSatisfy { ("0"..."9").contains($0) || $0 == " " }
        return straightIn ? [.beforeCaret] : []
    }

    /// `key` answered with `response`: what it typed or the input method put in with it is the last typed
    /// (`LastTyped.answered`, with what the field told before the caret for it), unless a snippet's caret went back into
    /// it (its `{cursor}`): nothing of the character before the caret is known then.
    func lastTypedAnswered(_ key: KeyEvent, _ response: Composer.Response) {
        let inserted = response.effects.compactMap { if case let .commit(text) = $0 { intoField(text) } else { nil } }.last
        lastTyped.answered(key, passedOn: !response.handled, inserted: inserted, at: ProcessInfo.processInfo.systemUptime,
                           told: keyContext.map(toldBeforeCaret) ?? .unknown)
        if response.effects.contains(where: { if case .moveCaret = $0 { true } else { false } }) { lastTyped.forget() }
    }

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
        perform(effects)
        if effects.contains(where: { if case .commit = $0 { true } else { false } }) { lastTyped.clicked() } else { lastTyped.forget() }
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
    /// says, whoever typed it (nothing there: the start); where it says nothing (not read, a terminal, a password
    /// manager), what the session knows: the key typed straight in last, else the last text the input method put in
    /// (`LastTyped.insertedCharacter`: a candidate picked with a key or a click, pinyin put in as typed, punctuation).
    /// Nil where none of these is known either: the list opens, as at the start. What the field says isn't believed
    /// where it is a character ⌫ took out since the last one typed: the memory decides (`believed`).
    private func characterBeforeTrigger(in context: FieldContext) -> Character? {
        if context.selectedRange?.isEmpty == false { return nil }
        guard !(context.field ?? field).textStaysHere, context.read.contains(.beforeCaret) else {
            return remembered(lastTyped.character) ?? remembered(lastTyped.insertedCharacter)
        }
        switch context.beforeCaret {
        case .unknown: return remembered(lastTyped.character) ?? remembered(lastTyped.insertedCharacter)
        case .nothing: return nil
        case let .text(before): return believed(before.last)
        }
    }

    /// What is before the caret for `.` `,` `:`: as for the magic key (a selection: nothing; what the field says, the
    /// memory deciding where it tells a character ⌫ took out: `believed`), else the field's last ASCII digit the session
    /// knows (`LastTyped.fieldCharacter`).
    private func characterBeforeDigitPunctuation(in context: FieldContext) -> Character? {
        if context.selectedRange?.isEmpty == false { return nil }
        if context.read.contains(.beforeCaret), context.beforeCaret == .nothing { return nil }
        if !(context.field ?? field).textStaysHere, context.read.contains(.text), let text = context.text {
            return believed(text.before.last)
        }
        if !(context.field ?? field).textStaysHere, case let .text(before) = context.beforeCaret,
           context.read.contains(.beforeCaret) { return believed(before.last) }
        return remembered(lastTyped.fieldCharacter)
    }

    /// `told`, what the field tells before the caret, unless it is a character ⌫ took out since the last one typed
    /// (`LastTyped.deleted`) and not the one the run still ends with: such a field hasn't caught up with the ⌫
    /// (Microsoft Teams's web view tells its caret where it was before it, 2.5 s later too: measured 2026-12-17). What
    /// was typed is believed then: the run's last character, or where ⌫ took the whole run out, what was before it
    /// (`LastTyped.beforeRun`: text already there, a line's start; nil, the start, where it is nothing or not known).
    /// Unless the caret may have moved since (`caretMovedSinceTyped`): it is then somewhere the keys don't tell, and the
    /// field decides. The same for the magic key and digit punctuation, in every field.
    private func believed(_ told: Character?) -> Character? {
        guard let told, lastTyped.deleted.contains(told), lastTyped.character != told, !caretMovedSinceTyped else { return told }
        return lastTyped.character ?? lastTyped.beforeRun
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

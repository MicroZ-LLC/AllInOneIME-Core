import Foundation

extension InputSession {
    func digitPunctuationWants(for key: KeyEvent, context: FieldContext) -> FieldContext.Parts {
        guard composer.input == .language(.chinese), !composer.isComposing,
            [".", ",", ":"].contains(key.printableText ?? ""), !(context.field ?? field).secure
        else { return [] }
        return (context.field ?? field).textStaysHere ? [.selectedRange] : [.selectedRange, .beforeCaret]
    }

    func lastTypedBeforeKey(_ context: FieldContext) {
        lastTyped.keyCame()
        dropStaleRead()
        lastTyped.endRun(
            moved: { services.buttonUsedWithin?($0) ?? caretMayHaveMoved(within: $0) },
            now: ProcessInfo.processInfo.systemUptime, staleHost: services.staleAfterBackspace(currentField.app))
        if context.selectedRange?.isEmpty == false { lastTyped.forget() }
    }

    func dropStaleRead() {
        let now = ProcessInfo.processInfo.systemUptime
        lastTyped.dropRead(moved: { caretMayHaveMoved(within: $0) }, now: now)
    }

    func lastTypedPutIn(_ text: String, byKey: Bool) {
        lastTyped.putIn(text, at: ProcessInfo.processInfo.systemUptime, told: toldBeforeCaretNow())
        lastTyped.caretOffsetRead.textPutIn()
        if !byKey { lastTyped.clicked() }
    }

    func rowPicked(_ row: Int) -> Bool {
        dropStaleRead()
        let was = lastTyped
        guard clipboardPick(row) || suggestionsPick(row) || agentResultPick(row) || oneAtSaidWhy(row) else { return false }
        if lastTyped == was { lastTyped.forget() }
        return true
    }

    func clipboardTakesKey(_ event: KeyEvent, _ context: FieldContext) -> Bool? {
        if let taken = agentResultTakesKey(event) { return taken }
        let (was, shown, reading) = (lastTyped, clipboard.shown, clipboard.reading != nil)
        guard let taken = clipboardBeforeKey(event, context) else { return nil }
        if !shown, !reading, clipboard.reading != nil {
            askBeforeRun(composing: true)
        } else if lastTyped == was, !(taken && shown && clipboard.shown) {
            lastTyped.forget()
        }
        if taken { lastTyped.caretOffsetRead.keyLeftFieldAlone() }
        return taken
    }

    private func toldBeforeCaretNow() -> FieldContext.BeforeCaret {
        var told = keyContext.map(toldBeforeCaret) ?? .unknown
        if case let .text(text) = told, behind(text.last) {
            let before: Character?? = lastTyped.runEnd.map { .some($0) } ?? lastTyped.beforeRun
            told = before.map { $0.map { .text(String($0)) } ?? .nothing } ?? .unknown
        }
        return told
    }

    func performAnswer(_ effects: [Composer.Effect]) -> FieldContext.BeforeCaret {
        let told = toldBeforeCaretNow()
        performKeepingMemory(effects)
        return told
    }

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
        guard commits, !others else { return }
        let read = lastTyped.caretOffsetRead
        lastTyped = before
        lastTyped.caretOffsetRead = read
    }

    func lastTypedAnswered(_ key: KeyEvent, _ response: Composer.Response, told: FieldContext.BeforeCaret) {
        let put = response.effects.compactMap { if case let .commit(text) = $0 { intoField(text) } else { nil } }
        let inserted = put.isEmpty ? nil : put.joined()
        let typedBefore = lastTyped.runEnd ?? lastTyped.insertedCharacter
        lastTyped.answered(
            key, passedOn: !response.handled, inserted: inserted, at: ProcessInfo.processInfo.systemUptime,
            told: told, staleHost: services.staleAfterBackspace(currentField.app))
        if response.effects.contains(where: { if case .moveCaret = $0 { true } else { false } }) { lastTyped.forget() }
        if response.handled, !response.effects.contains(where: \.changesField) { lastTyped.caretOffsetRead.keyLeftFieldAlone() }
        if composer.magicChord?.matches(key, roles: composer.modifierRoles) != true {
            askBeforeRun(composing: response.handled && inserted == nil && composer.isComposing)
        }
        guard !response.handled, inserted == nil else { return }
        guard key.printableText == nil else { return lastTyped.caretOffsetRead.textPutIn() }
        askCaretOffset(after: key)
        followSentText(key, typedBefore: typedBefore)
    }

    func passPasteKeyToApp() {
        emit(.platform(.passPasteKey))
        lastTyped.pasted(at: ProcessInfo.processInfo.systemUptime)
    }

    func askBeforeRun(composing: Bool = false) {
        guard !fieldTextStaysHere, fieldToldNone,
            let id = lastTyped.awaitBeforeRun(composing: composing, at: ProcessInfo.processInfo.systemUptime)
        else { return }
        emit(.readBeforeRun(id: id, focus: fieldSession))
    }

    func beforeRunRead(_ text: String?, id: Int, focus: Int) {
        guard focus == fieldSession, fieldToldNone else { return }
        dropStaleRead()
        lastTyped.toldBeforeRun(text, id: id)
    }

    private var fieldToldNone: Bool { passwordField == .no && !secureInputActive() }

    private func toldBeforeCaret(_ context: FieldContext) -> FieldContext.BeforeCaret {
        guard context.read.contains(.beforeCaret), !(context.field ?? field).textStaysHere,
            context.selectedRange?.isEmpty != false
        else { return .unknown }
        return context.beforeCaret
    }

    func pickClicked(_ choice: Int) {
        let effects = composer.pickClicked(choice)
        let told = toldBeforeCaretNow()
        performKeepingMemory(effects)
        let put = effects.compactMap { if case let .commit(text) = $0 { intoField(text) } else { nil } }
        if put.isEmpty {
            _ = englishWords?.mixed.takeCommit()
            return lastTyped.forget()
        }
        autoLanguagePut(put.joined())
        followBefore()
        lastTyped.putIn(put.joined(), at: ProcessInfo.processInfo.systemUptime, told: told)
        lastTyped.clicked()
    }

    func performBeforeKey(_ effects: [Composer.Effect]) {
        perform(effects)
        let put = effects.last { if case .commit = $0 { true } else { false } }
        guard case let .commit(text)? = put, let last = text.last, keyContext != nil else { return }
        keyContext?.read.insert(.beforeCaret)
        keyContext?.beforeCaret = .text(String(last))
    }

    func characterBeforeCaret() -> Character? {
        keyContext.flatMap { characterBeforeCaret(in: $0, key: keyBeingHandled) }
    }

    func characterBeforeCaret(in context: FieldContext, key: KeyEvent?) -> Character? {
        if [".", ",", ":"].contains(key?.printableText ?? "") {
            return characterBeforeDigitPunctuation(in: context)
        }
        return characterBeforeTrigger(in: context)
    }

    private func characterBeforeTrigger(in context: FieldContext) -> Character? {
        if context.selectedRange?.isEmpty == false { return nil }
        guard !(context.field ?? field).textStaysHere, context.read.contains(.beforeCaret) else { return rememberedBeforeTrigger() }
        switch context.beforeCaret {
        case .unknown: return rememberedBeforeTrigger()
        case .nothing: return nil
        case let .text(before):
            if tellsSentText(before.last, in: context) { return nil }
            let believed = believed(before.last, unknown: nil)
            if let last = before.last, believed == last, !Composer.opensList(after: last),
                !putInBySession(last), !pasteJustSeen, emptyByAccessibility()
            {
                return nil
            }
            if let believed, believed != before.last, !Composer.opensList(after: believed), !pasteJustSeen, beforeRunDecides(believed),
                emptyByAccessibility()
            {
                return nil
            }
            logClickedBack(told: before.last, believed: believed)
            return believed
        }
    }

    private var pasteJustSeen: Bool { lastTyped.pasteJustSeen(now: ProcessInfo.processInfo.systemUptime) }

    private func putInBySession(_ last: Character) -> Bool {
        (lastTyped.runEnd == last || lastTyped.insertedCharacter == last) && !caretMovedSinceTyped
    }

    private func beforeRunDecides(_ believed: Character) -> Bool {
        guard services.staleAfterBackspace(currentField.app), lastTyped.runEnd == nil, !lastTyped.beforeRunIsSessionText,
            case let .some(before)? = lastTyped.beforeRun
        else { return false }
        return before == believed
    }

    private func emptyByAccessibility() -> Bool { caretOffsetNow() == 0 }

    private func logClickedBack(told: Character?, believed: Character?) {
        guard lastTyped.keptByClick, services.staleAfterBackspace(currentField.app) else { return }
        let tookOut = told.map { lastTyped.deleted.contains($0) } ?? false
        log.notice(
            "magic key after a click: told a character taken out \(tookOut), mouse used since \(caretMovedSinceTyped), memory decided \(believed != told) (\(lastTyped.deleted.count) taken out)"
        )
    }

    private func rememberedBeforeTrigger() -> Character? {
        remembered(lastTyped.character) ?? remembered(lastTyped.beforeTakenOutRun ?? lastTyped.insertedCharacter)
    }

    private func characterBeforeDigitPunctuation(in context: FieldContext) -> Character? {
        if context.selectedRange?.isEmpty == false { return nil }
        let told = toldBeforePunctuation(in: context)
        if let digit = lastTyped.fieldCharacter, !clickedSinceTyped, lastTyped.digitStandsBehind(told.flatMap { $0 }) { return digit }
        if context.read.contains(.beforeCaret), context.beforeCaret == .nothing { return nil }
        if let told {
            let late = told.map { ("0"..."9").contains($0) && lastTyped.standsBeforeTheLastTyped($0) } ?? false
            return (late && !clickedSinceTyped ? lastTyped.runEnd : nil) ?? believed(told, unknown: told)
        }
        return remembered(lastTyped.beforeTakenOutRun ?? lastTyped.fieldCharacter)
    }

    private func toldBeforePunctuation(in context: FieldContext) -> Character?? {
        guard !(context.field ?? field).textStaysHere else { return nil }
        if context.read.contains(.text), let text = context.text { return .some(text.before.last) }
        guard context.read.contains(.beforeCaret), case let .text(before) = context.beforeCaret else { return nil }
        return .some(before.last)
    }

    private func believed(_ told: Character?, unknown: Character?) -> Character? {
        guard behind(told) else { return told }
        if let character = lastTyped.runEnd { return character }
        if let before = lastTyped.beforeRun { return before }
        guard lastTyped.tookPutIn else { return unknown }
        return services.staleAfterBackspace(currentField.app) ? unknown : told
    }

    private func behind(_ told: Character?) -> Bool {
        guard let told else { return false }
        guard lastTyped.deleted.contains(told), lastTyped.runEnd != told else { return false }
        return services.staleAfterBackspace(currentField.app) || !caretMovedSinceTyped
    }

    private func remembered(_ character: Character?) -> Character? { caretMovedSinceTyped ? nil : character }

    private var clickedSinceTyped: Bool {
        let since = ProcessInfo.processInfo.systemUptime - lastTyped.time - lastTyped.ownClick
        return since > 0 && mouseMovedCaret(within: since)
    }

    private var caretMovedSinceTyped: Bool {
        let since = ProcessInfo.processInfo.systemUptime - lastTyped.time - lastTyped.ownClick
        return since > 0 && caretMayHaveMoved(within: since)
    }
}

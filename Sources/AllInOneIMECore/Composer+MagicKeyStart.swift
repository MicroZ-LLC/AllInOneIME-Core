import Foundation

extension Composer {
    func magicKeyAtStart() -> Bool { Self.opensList(after: characterBeforeCaret()) }

    public static let zeroWidthFillers: Set<Character> = ["\u{200B}", "\u{FEFF}", "\u{2060}"]

    public static func opensList(after before: Character?) -> Bool {
        guard let before else { return true }
        return before.isNewline || zeroWidthFillers.contains(before)
    }

    func openCommandList(byChord: Bool) -> Response {
        let told = readSelection()
        selection = told.flatMap { Selection.isNone($0.text) ? nil : $0 }
        selectionFits = (selection?.text.count ?? 0) <= Self.maxSelectionLength
        selectionPending = selection == nil && selectionFollows()
        parkedForSelection = nil
        let onlyBlanks = told != nil && selection == nil
        selectionTold = onlyBlanks && !selectionPending ? false : selectionRangeTold()
        selectionMayBeBlank = onlyBlanks || selectionToldIsTheFirstCharacter()
        selectionEnded = told == nil && !selectionPending && selectionTold == true
        draft = commandTrigger
        paletteHighlight = 0
        oneAtReset()
        oneAtCache = nil
        selectionChinese.read = nil
        reselection.reset()
        setLevelOnePhase()
        draftOpenedByChord = byChord
        return .consumed([.updateMarkedText, .showPanel])
    }

    var commandPrefix: String { commandTriggerOn ? commandTrigger : "" }

    var triggerWhileOn: String? { commandTriggerOn ? commandTrigger : nil }

    var draftStartsWithTrigger: Bool { draft.hasPrefix(commandTrigger) && (commandTriggerOn || draftOpenedByChord) }

    var showsOnlyTheCaret: Bool { draftOpenedByChord && draft == commandTrigger && !isLevelTwo }

    var opensOnChord: Bool { !isLevelTwo && draft.isEmpty && voice == .off }

    func isIdleMagicChord(_ event: KeyEvent) -> Bool {
        !opensOnChord && magicChord?.matches(event, roles: modifierRoles) == true && (!isActionKey(event) || event.isRepeat)
    }

    func handleMagicChord(_ event: KeyEvent) -> Response? {
        guard let chord = magicChord, chord.matches(event, roles: modifierRoles) else { return nil }
        guard opensOnChord else { return isIdleMagicChord(event) ? .consumed() : nil }
        if event.isRepeat { return .consumed() }
        let composed = engineState.isComposing || pendingAccent != nil || !hangul.isEmpty
        return .consumed((composed ? commitAll() : []) + openCommandList(byChord: true).effects)
    }

    func typedByUser(_ text: String) -> String {
        draftOpenedByChord && text.hasPrefix(commandTrigger) ? String(text.dropFirst(commandTrigger.count)) : text
    }

    func afterPutting(_ effects: [Effect], _ handle: () -> Response) -> Response {
        let put = effects.last { if case .commit = $0 { true } else { false } }
        guard case let .commit(text)? = put, let last = text.last else { return handle() }
        let told = characterBeforeCaret
        characterBeforeCaret = { last }
        defer { characterBeforeCaret = told }
        return handle()
    }
}

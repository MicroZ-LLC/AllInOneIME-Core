import Foundation

package struct OneAtList {
    package static let pause: TimeInterval = 0.5

    var top = 0
    var open: String?
    var waiting: (text: String, id: Int)?
    var waits = 0
    var runsNow = false
    var parkedRuns = false
    var replayedRuns = false

    mutating func reset() {
        (top, open, waiting) = (0, nil, nil)
    }
}

extension Composer {
    var wordsToPick: Bool {
        guard engineState.isComposing else { return false }
        let line = engineState.preedit
        return !engineState.candidates.isEmpty || line.isEmpty || PinyinLine.Whole(line).picked != line
    }

    var allWordsPicked: Bool { codeWord == nil && modeWantsPanel == nil && engineState.isComposing && !wordsToPick }

    public var oneAtTypesWords: Bool { oneAt != nil && wordsToPick && !oneAtListOpen }

    public var oneAtFolded: Bool {
        guard oneAt != nil, !oneAtListOpen else { return false }
        if wordsToPick { return true }
        if draft == commandTrigger, hangul.isEmpty { return false }
        return oneAtRows.count > 1
    }

    public var oneAtNamed: OneAt.Action? {
        guard let letters = oneAt?.letters?.lowercased() else { return nil }
        let rows = oneAtRows
        guard rows.indices.contains(oneAtHighlighted) else { return nil }
        let row = rows[oneAtHighlighted]
        switch row {
        case let .open(result): return row.isSystemSettings || lettersName(result, letters) ? row : nil
        case let .insert(insert): return insert.strong && lettersName(insert, letters) ? row : nil
        case let .command(command): return lettersName(command, letters) ? row : nil
        default: return nil
        }
    }

    public var oneAtSpelledOut: Command? {
        guard let letters = oneAt?.letters?.lowercased() else { return nil }
        return commands.first { $0.name == letters }
    }

    func oneAtSpelled(_ text: String, _ letters: String?) -> String? {
        guard let letters else { return oneAtCache?.key.text == text ? oneAtCache?.key.spelled : nil }
        return engineState.isComposing ? engineState.preedit.filter(\.isLetter) : letters
    }

    public var returnPutsLetters: Bool {
        guard wordsToPick, voice == .off, !oneAtList.runsNow else { return false }
        if isLevelTwo { return typesRefine }
        return oneAt == nil ? draftCommand != nil : !oneAtListOpen && oneAtNamed == nil
    }

    var draftLeftAsTyped: String { oneAt != nil && engineState.isComposing && draft == commandTrigger ? "" : draft }

    var followUpWordsToPick: Bool { isLevelTwo && canRefine && !showsHandoff && wordsToPick }

    func returnThatRuns(_ event: KeyEvent) -> KeyEvent {
        let key = returnForCommandDraft(event)
        oneAtList.runsNow = key != event || oneAtList.replayedRuns
        return key
    }

    func replayParked(_ event: KeyEvent, runs: Bool) -> [Effect] {
        oneAtList.replayedRuns = runs
        defer { oneAtList.replayedRuns = false }
        return handleKeyDown(event).effects
    }

    func putsLetters(_ event: KeyEvent) -> Bool {
        (event.key == .enter || event.key == .keypadEnter) && event.modifiers.subtracting(.capsLock).isEmpty && returnPutsLetters
    }

    private var oneAtListOpen: Bool { oneAtList.open != nil && oneAtList.open == oneAtListText }

    private var oneAtListText: String {
        [draft, engineState.isComposing ? engine?.rawInput ?? "" : "", hangul.preedit].joined(separator: "\u{0}")
    }

    func openOneAtList() { (oneAtList.open, oneAtList.waiting) = (oneAtListText, nil) }

    package func waitToOpenOneAtList() -> Int? {
        guard oneAtFolded, !wordsToPick else {
            oneAtList.waiting = nil
            return nil
        }
        let text = oneAtListText
        guard oneAtList.waiting?.text != text else { return nil }
        oneAtList.waits += 1
        oneAtList.waiting = (text, oneAtList.waits)
        return oneAtList.waits
    }

    package func oneAtPaused(id: Int) -> [Effect] {
        guard oneAtList.waiting?.id == id, oneAtList.waiting?.text == oneAtListText, oneAtFolded, !wordsToPick else { return [] }
        openOneAtList()
        return [.showPanel]
    }

    func oneAtLeavesToTyping(_ event: KeyEvent) -> Bool {
        guard oneAtTypesWords else { return false }
        let named = oneAtNamed != nil
        switch event.key {
        case .pageUp, .pageDown: return true
        case .escape: return candidatesExpanded
        case .arrow(.up), .arrow(.down), .tab: return !named
        case .arrow(.left), .arrow(.right): return event.modifiers.subtracting(.capsLock).isEmpty
        default: return putsLetters(event)
        }
    }
}

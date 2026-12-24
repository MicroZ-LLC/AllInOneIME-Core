import Foundation

extension Composer {
    static func isCodeWordCharacter(_ character: Character) -> Bool {
        SuggestionsToken.isIdentifierCharacter(Character(SuggestionsToken.normalized(String(character))))
    }

    public var codeWord: String? {
        guard coding, !draft.isEmpty, selection == nil, !isLevelTwo, draft.allSatisfy(Self.isCodeWordCharacter) else { return nil }
        return draft
    }

    func startsCodeWord(_ text: String) -> Bool {
        guard coding, !isComposing, let first = text.first, !Character(SuggestionsToken.normalized(String(first))).isNumber
        else { return false }
        return text.allSatisfy(Self.isCodeWordCharacter) && holdsCodeWord()
    }

    func handleCodeWordKey(_ event: KeyEvent) -> Response? {
        guard coding, voice == .off, pendingAccent == nil else { return nil }
        let modifiers = event.modifiers.subtracting(.capsLock).subtracting(.sides)
        let text = modifiers.isSubset(of: .shift) && !event.isDeadKey ? event.printableText : nil
        let typesWord = text.map { $0.allSatisfy(Self.isCodeWordCharacter) } == true
        guard codeWord != nil else {
            guard typesWord, let text, startsCodeWord(text) else { return nil }
            insertIntoDraft(text)
            setLevelOnePhase()
            return .consumed([.updateMarkedText])
        }
        guard holdsCodeWord() else { return endCodeWord(then: event) }
        if typesWord, let text {
            insertIntoDraft(text)
            return .consumed([.updateMarkedText])
        }
        if event.key == .backspace, modifiers.isEmpty {
            deleteBeforeCursor()
            setLevelOnePhase()
            return .consumed([.updateMarkedText])
        }
        return endCodeWord(then: event)
    }

    private func endCodeWord(then event: KeyEvent) -> Response {
        let word = draft
        let typed = endCodeWord()
        if commandTriggerOn, event.printableText == commandTrigger, !Self.opensList(after: word.last) {
            return Response(effects: typed, handled: false)
        }
        let next = handleOtherKeyDown(event)
        return Response(effects: typed + next.effects, handled: next.handled)
    }

    public func endCodeWord(inserting text: String? = nil) -> [Effect] {
        guard let word = codeWord else { return [] }
        return finish(committing: text ?? word, typed: word).filter { $0 != .hidePanel }
    }
}

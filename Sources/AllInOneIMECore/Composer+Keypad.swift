import Foundation

extension KeyEvent {
    var isKeypadCharacter: Bool { key == .character && ((0x54...0x57).contains(usage) || (0x59...0x63).contains(usage) || usage == 0x67) }
}

extension Composer {
    func keypadTextInZhuyin(_ event: KeyEvent) -> String? {
        guard typesZhuyin, event.isKeypadCharacter, event.modifiers.subtracting([.capsLock, .shift]).subtracting(.sides).isEmpty else {
            return nil
        }
        return event.printableText
    }

    func handleKeypadInZhuyin(_ event: KeyEvent, composing: Bool) -> Response? {
        guard let engine, let text = keypadTextInZhuyin(event) else { return nil }
        let converted = composing ? convertComposition(engine) : []
        guard draft.isEmpty, !modeCollects(text) else {
            appendTyped(text)
            setLevelOnePhase()
            return .consumed(converted + [.updateMarkedText, .showPanel])
        }
        guard composing else { return .passThrough }
        setLevelOnePhase()
        return .consumed(converted + [.commit(text), .updateMarkedText, .hidePanel])
    }

    func refineWithKeypadInZhuyin(_ event: KeyEvent) -> [Effect]? {
        guard let engine, let text = keypadTextInZhuyin(event) else { return nil }
        if engine.snapshot().isComposing { _ = convertComposition(engine) }
        appendRefine(text)
        return [.showPanel]
    }
}

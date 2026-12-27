import Foundation

extension Composer {
    public var refineCaret: Int { refineEditor.caret }

    public var refineSelection: Range<Int>? { refineEditor.selection }

    public var refineLineShown: (text: String, caret: Int, selection: Range<Int>?) {
        refineEditor.shown(
            composing: engineState.isComposing ? apartInDraft(engineState.preedit) : hangul.isEmpty ? nil : hangul.preedit)
    }

    func handleChatEditingKey(_ event: KeyEvent) -> Response? {
        guard isQuestionChat, typesRefine else { return nil }
        let modifiers = event.modifiers.subtracting(.capsLock), primary = Modifiers.kind(modifierRoles.primary)
        if let response = chatSelectionKey(event, modifiers: modifiers, primary: primary) { return response }
        if let response = lineMoveKey(event, modifiers: modifiers) ?? lineDeleteKey(event, modifiers: modifiers) { return response }
        if event.key == .escape, refineEditor.selection != nil {
            refineEditor.deselect()
            return .consumed([.showPanel])
        }
        guard modifiers == primary || modifiers == primary.union(.shift) else { return nil }
        let response = lineShortcut(event, shift: modifiers.contains(.shift))
        if response != nil { refineError = nil }
        return response
    }

    private func lineShortcut(_ event: KeyEvent, shift: Bool) -> Response? {
        switch (event.charactersIgnoringModifiers.lowercased(), shift) {
        case ("a", false):
            let converted = convertLinePinyin()
            refineEditor.selectAll()
            highlightOverride = nil
            return .consumed(converted + [.showPanel])
        case ("c", false):
            let converted = convertLinePinyin()
            guard let copied = refineEditor.selectedText ?? copyableText else { return .consumed(converted + [.showPanel]) }
            return .consumed(converted + [.copy(copied), .notice(messages.copied)])
        case ("x", false):
            let converted = convertLinePinyin()
            guard let cut = refineEditor.cut() else { return .consumed(converted + [.showPanel]) }
            highlightOverride = nil
            return .consumed(converted + [.copy(cut), .notice(messages.copied)])
        case ("v", false):
            return followUpPasteKey(event) ?? .consumed()
        case ("z", false):
            if let engine, engine.snapshot().isComposing {
                engine.clearComposition()
                engineState = engine.snapshot()
            } else if refineEditor.undo() {
                highlightOverride = nil
            }
            return .consumed([.showPanel])
        case ("z", true):
            let converted = convertLinePinyin()
            if refineEditor.redo() { highlightOverride = nil }
            return .consumed(converted + [.showPanel])
        default:
            return nil
        }
    }

    private func lineMoveKey(_ event: KeyEvent, modifiers: Modifiers) -> Response? {
        let roles = modifierRoles, rest = modifiers.subtracting(.shift), edge = event.key == .home || event.key == .end
        guard edge || event.key == .arrow(.left) || event.key == .arrow(.right) else { return nil }
        let stride: LineEditor.Stride
        if edge, rest.isEmpty {
            stride = .line
        } else if edge {
            return nil
        } else if rest.isEmpty {
            stride = .character
        } else if rest == Modifiers.kind(roles.word) {
            stride = .word
        } else if let lineEdge = roles.lineEdge, rest == Modifiers.kind(lineEdge) {
            stride = .line
        } else {
            return nil
        }
        let composing = engine?.snapshot().isComposing ?? false
        if modifiers.isEmpty, composing || refineText.isEmpty { return nil }
        guard composing || !refineText.isEmpty else { return .consumed() }
        let converted = convertLinePinyin()
        refineEditor.move(stride, forward: event.key == .arrow(.right) || event.key == .end, extending: modifiers.contains(.shift))
        (highlightOverride, refineError) = (nil, nil)
        return .consumed(converted + [.showPanel])
    }

    private func lineDeleteKey(_ event: KeyEvent, modifiers: Modifiers) -> Response? {
        guard event.key == .backspace, !modifiers.isSubset(of: .shift) else { return nil }
        let stride = Self.deletion(by: modifiers, roles: modifierRoles)
        if let engine, engine.snapshot().isComposing {
            guard stride != nil else { return .consumed() }
            engine.clearComposition()
            engineState = engine.snapshot()
            return .consumed([.showPanel])
        }
        if refineText.isEmpty { return stride == .line ? .consumed() : nil }
        guard let stride else { return .consumed() }
        if refineEditor.deleteBackward(stride) { (highlightOverride, refineError) = (nil, nil) }
        return .consumed([.showPanel])
    }

    static func deletion(by modifiers: Modifiers, roles: ModifierRoles) -> LineEditor.Stride? {
        let rest = modifiers.subtracting(.shift), word = Modifiers.kind(roles.word)
        if let lineEdge = roles.lineEdge.map(Modifiers.kind), rest.contains(lineEdge), rest.isSubset(of: lineEdge.union(word)) {
            return .line
        }
        return rest == word ? .word : nil
    }

    func convertLinePinyin() -> [Effect] {
        guard let engine, engine.snapshot().isComposing else { return [] }
        let effects = convertComposition(engine)
        engineState = engine.snapshot()
        return effects
    }

    func placeLineCaret(_ index: Int) -> [Effect]? {
        guard isQuestionChat, typesRefine, !engineState.isComposing else { return nil }
        _ = finishSyllable()
        refineEditor.placeCaret(at: index)
        (highlightOverride, chatTextSelection) = (nil, nil)
        return [.showPanel]
    }
}

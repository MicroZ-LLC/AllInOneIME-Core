import Foundation

extension Composer {
    var modeCollects: Bool {
        guard let session = translateMode, draft.isEmpty, selection == nil, !isLevelTwo, !coding else { return false }
        return !inputLanguage.matches(session.target, chinese: chineseCharacters) && !secureInputActive()
    }

    func modeCollects(_ text: String) -> Bool {
        modeCollects && !text.allSatisfy(\.isWhitespace)
    }

    var modeTranslating: Bool {
        if case let .translating(id) = phase, id == modeRequestID { return true }
        return false
    }

    public var inModeComposition: Bool {
        guard translateMode != nil, selection == nil else { return false }
        if modeTranslating { return true }
        guard !isLevelTwo else { return false }
        if !draft.isEmpty { return !draft.hasPrefix(commandTrigger) && codeWord == nil }
        return modeCollects && (engineState.isComposing || !hangul.isEmpty || pendingAccent != nil)
    }

    public func translateModeChip(choices: [OutputLanguage]? = nil) -> TranslateMode.Chip? {
        guard let session = translateMode, !coding else { return nil }
        return TranslateMode.Chip(source: inputLanguage, target: session.target, choices: choices, chinese: chineseCharacters)
    }

    var modeShownDraft: String? {
        guard inModeComposition else { return nil }
        let text = draft.replacingOccurrences(of: commandTrigger, with: hiddenTrigger).replacingOccurrences(of: "\n", with: Self.lineBreak)
        return text
    }

    var modeWantsPanel: Bool? {
        guard inModeComposition else { return nil }
        if modeTranslating || !draft.isEmpty || voice != .off { return true }
        return engineState.isComposing && !engineState.candidates.isEmpty
    }

    public func setTranslateMode(_ session: TranslateMode.Session?) -> [Effect] {
        guard session != translateMode else { return [] }
        var effects: [Effect] = []
        if session == nil, inModeComposition, !draft.isEmpty || modeTranslating {
            var text = draft
            if !isLevelTwo, let engine, engine.snapshot().isComposing { text += engine.commitComposition() ?? "" }
            effects = finish(committing: text, typed: text)
        }
        translateMode = session
        return effects + [.updateMarkedText]
    }

    func handleModeKey(_ event: KeyEvent) -> Response? {
        guard inModeComposition, !isLevelTwo, let engine else { return nil }
        let modifiers = event.modifiers.subtracting(.capsLock)
        switch event.key {
        case .enter, .keypadEnter:
            if modifiers.isEmpty { return .consumed(translateModeDraft(engine)) }
            if modifiers == .shift { return .consumed(modeDraftAsTyped(engine)) }
            return nil
        case .space where modifiers.isEmpty && actionKey == .space && !engine.snapshot().isComposing && !draft.isEmpty:
            insertIntoDraft(" ")
            return .consumed([.updateMarkedText])
        default:
            return nil
        }
    }

    func translateModeDraft(_ engine: PinyinEngine) -> [Effect] {
        let effects = engine.snapshot().isComposing ? convertComposition(engine) : []
        let text = draft.trimmingCharacters(in: .whitespacesAndNewlines)
        guard let session = translateMode, !text.isEmpty else {
            setLevelOnePhase()
            return effects + [.updateMarkedText]
        }
        let language = Language.of(text, french: inputLanguages.contains(.french))
        if OutputLanguage.of(text, language: language, chinese: chineseCharacters).isSame(as: session.target) {
            return effects + finish(committing: draft, typed: draft)
        }
        if let refusal = aiRefusal() { return effects + finish(committing: draft, typed: draft) + [.notice(refusal)] }
        if secureInputActive() { return effects + modeFailed(translateModeMessages.secureInput) }
        requestCounter += 1
        modeRequestID = requestCounter
        phase = .translating(id: requestCounter)
        result = .empty
        activeCommand = nil
        highlightOverride = nil
        return effects + [.startTranslateMode(input: text, session: session, id: requestCounter), .updateMarkedText, .showPanel]
    }

    func modeDraftAsTyped(_ engine: PinyinEngine) -> [Effect] {
        let effects = engine.snapshot().isComposing ? convertComposition(engine) : []
        return effects + finish(committing: draft, typed: draft)
    }

    func handleModeTranslatingKey(_ event: KeyEvent) -> Response? {
        guard modeTranslating else { return nil }
        let modifiers = event.modifiers.subtracting(.capsLock)
        switch event.key {
        case .escape:
            return .consumed(backToDraft())
        case .backspace:
            let back = backToDraft()
            return .consumed(back + handleLevelOne(event).effects)
        case .enter, .keypadEnter:
            return .consumed(modifiers == .shift ? finish(committing: draft, typed: draft) : [])
        default:
            guard event.printableText != nil, modifiers.isSubset(of: .shift) else { return .consumed() }
            let back = backToDraft()
            return .consumed(back + handleLevelOne(event).effects)
        }
    }

    func receiveModeTranslation(_ newResult: ConversionResult, isFinal: Bool) -> [Effect] {
        result = newResult
        guard isFinal else { return [] }
        let line = newResult.translations.first?.line.text ?? newResult.versions.first?.text ?? ""
        let text = line.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !text.isEmpty else { return modeFailed(messages.noResult) }
        phase = .drafting
        if typesResults { return finish(committing: "", selection: .replaced) + [.typeOut(text)] }
        return finish(committing: text)
    }

    func modeFailed(_ message: String) -> [Effect] {
        modeRequestID = nil
        result = .empty
        setLevelOnePhase()
        return [.updateMarkedText, .notice(translateModeMessages.failed(message))]
    }
}

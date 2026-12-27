import Foundation

public struct AgentResult: Equatable, Sendable {
    public var title: String
    public var text: String

    public init(title: String, text: String) {
        self.title = title
        self.text = text
    }
}

extension InputSession {
    public var agentResultShown: Bool { agentResult != nil }

    public func showAgentResult(_ result: AgentResult) -> [SessionOutput] {
        collect {
            guard agentResultMayShow, !ClipboardTextPreview.body(result.text).isEmpty else { return }
            autocompleteLeft(.ignored)
            suggestionsBoundary()
            suggestionsUpdate()
            agentResult = result
            log.notice("background task's result: shown at the caret (\(result.text.count) characters)")
            emit(.panel(agentResultPanel()))
        }
    }

    public func hideAgentResult() -> [SessionOutput] { collect { agentResultHide() } }

    private var agentResultMayShow: Bool {
        keptDraft == nil && !composer.isComposing && !composer.wantsPanel && composer.voice == .off
            && !clipboard.shown && clipboard.reading == nil && !agentResultFieldIsPrivate
    }

    private var agentResultFieldIsPrivate: Bool { fieldIsPrivate(unknown: passwordFieldAwaited) }

    func agentResultPanel() -> PanelModel? {
        guard let result = agentResult, !composer.wantsPanel else { return nil }
        let t = InterfaceWords(language: UIText.language)
        let enter = Platform.current.terms.enter
        let (shown, rest) = Self.agentResultPreview(result.text, language: t.language)
        let title = result.title.split(whereSeparator: \.isNewline).first.map {
            SessionText.preview(String($0), limit: Self.agentTitleLength)
        }
        return keyHinted(
            PanelModel(
                rows: [PanelModel.Row(label: "", text: shown, kind: .candidate)], highlighted: 0,
                footer: t.tr("\(enter) 放进去 · Esc 收起", "\(enter) insert · Esc close"),
                detail: notice ?? [rest, title].compactMap(\.self).joined(separator: " · ")))
    }

    static let agentTitleLength = 40
    static let agentResultLines = 10
    static let agentResultLength = 400

    static func agentResultPreview(_ text: String, language: String) -> (shown: String, rest: String?) {
        let body = ClipboardTextPreview.body(text)
        let lines = body.split(omittingEmptySubsequences: false, whereSeparator: \.isNewline)
        let head = lines.prefix(agentResultLines).joined(separator: "\n")
        let shown = SessionText.preview(head, limit: agentResultLength)
        let shownLines = shown.split(omittingEmptySubsequences: false, whereSeparator: \.isNewline).count
        guard shownLines < lines.count || shown != head else { return (body, nil) }
        let rest = ClipboardTextPreview.footer(
            lines: lines.count, hidden: lines.count - shownLines, characters: body.count, cut: true, language: language)
        return (shown == head ? head + "\n…" : shown, rest)
    }

    func agentResultTakesKey(_ event: KeyEvent) -> Bool? {
        guard let result = agentResult else { return nil }
        guard event.modifiers.subtracting(.capsLock).subtracting(.sides).isEmpty, Self.rowsKeys.contains(event.key) else {
            agentResultHide()
            return nil
        }
        clipboardTookKey()
        switch event.key {
        case .enter, .keypadEnter, .tab:
            agentResultPut(result, byKey: true)
        case .arrow(.right), .escape:
            emit(.rowsTookKey)
            agentResultHide()
        default:
            emit(.rowsTookKey)
        }
        lastTyped.caretOffsetRead.keyLeftFieldAlone()
        return true
    }

    func agentResultPick(_ row: Int) -> Bool {
        guard let result = agentResult, row == 0 else { return false }
        agentResultPut(result, byKey: false)
        return true
    }

    private func agentResultPut(_ result: AgentResult, byKey: Bool) {
        guard !agentResultFieldIsPrivate else { return agentResultHide() }
        agentResult = nil
        log.notice("background task's result: put in at the caret (\(result.text.count) characters)")
        let put = intoField(result.text)
        if byKey { emit(.rowByKey) }
        emit(.commit(put))
        lastTypedPutIn(put, byKey: byKey)
        suggestionsBoundary()
        emit(.panel(nil))
    }

    func agentResultHide() {
        guard agentResult != nil else { return }
        agentResult = nil
        emit(.panel(composer.wantsPanel ? panelModel() : nil))
    }

    func agentResultMakesWay() {
        if composer.isComposing || composer.voice != .off { agentResultHide() }
    }

    func caretPanelsHide() {
        clipboardHide()
        agentResultHide()
    }
}

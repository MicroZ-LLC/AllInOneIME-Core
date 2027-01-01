import Foundation

public struct RowsServices {
    public var composer: Composer
    public var suggestions: SuggestionsServices
    public var plugins: () -> [InstalledPlugin]
    public var extensions: (Config) -> ExtensionIndex
    public var extensionPreferences: @Sendable (ExtensionBundle, Config) -> [String: String]

    public init(
        composer: Composer, suggestions: SuggestionsServices, plugins: @escaping () -> [InstalledPlugin] = { [] },
        extensions: @escaping (Config) -> ExtensionIndex = { _ in .empty },
        extensionPreferences: @escaping @Sendable (ExtensionBundle, Config) -> [String: String] = { _, _ in [:] }
    ) {
        self.composer = composer
        self.suggestions = suggestions
        self.plugins = plugins
        self.extensions = extensions
        self.extensionPreferences = extensionPreferences
    }

    func offer(_ services: inout SessionServices) {
        services.suggestions = suggestions
        services.plugins = { [plugins] _ in plugins() }
        services.loadExtensions = { [extensions] config, _ in extensions(config) }
        services.extensionPreferences = extensionPreferences
    }
}

extension AutocompleteLine {
    public var rows: PanelModel? {
        guard !session.typedOn.wantsPanel else { return nil }
        return session.suggesting.shown ? session.suggestionsPanel() : session.agentResultPanel()
    }

    public func takeRowActions() -> [RowAction] {
        defer { held.rowActions = [] }
        return held.rowActions
    }

    func rowActions(_ outputs: [SessionOutput]) -> [RowAction] {
        var check: ReplacementCheck?
        return outputs.compactMap { output in
            switch output {
            case .panel: return .show
            case let .startTimer(.suggestions(timer), after): return .wait(timer, seconds: after)
            case let .moveCaret(back, after): return .moveCaret(back: back, after: after)
            case let .checkNextReplace(next): check = next
            case let .replace(text, _):
                defer { check = nil }
                return check.map { .replace(text, $0) }
            default: break
            }
            return nil
        }
    }

    public func codeHoldsTheWord() -> Bool { session.codeHoldsTheWord() }

    public func prefixFinished(by typed: String) -> Bool { session.suggestionsPrefixFinished(by: typed) }

    public func keepsFromLearning(_ word: String) -> Bool { session.suggestionsKeepFromLearning(word) }

    public func rowsEnded() -> [Action] {
        collect {
            session.agentResultHide()
            session.suggestionsBoundary()
            session.suggestionsUpdate()
        }
    }

    public func rowsLeft() -> [Action] {
        held.text = nil
        return collect {
            session.agentResultHide()
            session.suggestionsLeft()
        }
    }

    public func pick(_ choice: Int) -> [Action]? {
        var picked = false
        let actions = collect { picked = session.agentResultPick(choice) || session.suggestionsPick(choice - session.suggesting.top) }
        return picked ? actions : nil
    }

    public func scroll(_ steps: Int) -> [Action]? {
        var scrolled = false
        let actions = collect { scrolled = session.suggestionsScroll(steps) }
        return scrolled ? actions : nil
    }

    public func rowsStand(in field: Field) -> Bool { !field.selects && follows(field.before, of: field) }

    func tokenLeft(in field: Field) -> Bool {
        defer { (held.text, held.word) = (field.before, session.typedOn.codeWord ?? "") }
        return field.selects || !follows(field.before, of: field) && held.text != field.before
    }

    private func follows(_ before: String, of field: Field) -> Bool {
        let (token, word) = (session.suggesting.token, session.typedOn.codeWord ?? "")
        let put = token.hasSuffix(word) ? String(token.dropLast(word.count)) : token
        return put.isEmpty || before.hasSuffix(put) || before.isEmpty && field.after == nil
    }
}

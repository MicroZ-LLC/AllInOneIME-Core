import Foundation

public struct ReportHooks {
    public var context: (_ typed: Bool) -> IssueDraft.Context = { _ in IssueDraft.Context() }
    public var usesAI: () -> Bool = { false }
    public var screenshot: (_ typed: Bool) -> ReportScreenshot = { _ in .none }

    public init() {}
}

public enum ReportScreenshot: Equatable, Sendable {
    case panel
    case window
    case notAllowed
    case none
}

extension Composer {
    public enum ReportStep: Equatable, Sendable {
        case deadline(id: Int, seconds: TimeInterval)
        case copyScreenshot(panel: Bool)
    }

    func startReport(_ command: Command, sentence: String) -> Response {
        guard !secureInputActive() else { return .consumed([.updateMarkedText, .notice(messages.secureInputCommand)]) }
        requestCounter += 1
        result = .empty
        searchResults = []
        highlightOverride = nil
        activeCommand = command
        let context = report.context(!draft.isEmpty)
        let template = IssueDraft.template(sentence: sentence, context: context, diagnostics: issueDiagnostics())
        pendingIssue = template
        guard report.usesAI() else {
            phase = .choosing
            return .consumed([.updateMarkedText, .showPanel])
        }
        let id = requestCounter
        phase = .translating(id: id)
        return .consumed([.updateMarkedText, .showPanel, .startCommand(command, input: IssueDraft.prompt(for: template), id: id),
                          .report(.deadline(id: id, seconds: IssueDraft.timeout))])
    }

    public func reportIssue() -> [Effect] {
        startReport(.reportIssue, sentence: "").effects
    }

    var reportChoices: [Choice] {
        guard let issue = pendingIssue else { return [] }
        if case .translating = phase {
            let title = IssueDraft.preview(result.versions.first?.text ?? "").title
            return [Choice(label: "⏎", kind: .issue(issue.url), text: title, isComplete: false)]
        }
        return [Choice(label: "⏎", kind: .issue(issue.url), text: issue.title, isComplete: true)]
    }

    func receiveReport(_ newResult: ConversionResult, isFinal: Bool) -> [Effect] {
        result = newResult
        guard isFinal else { return [.showPanel] }
        if let template = pendingIssue, let written = IssueDraft.written(newResult.versions.first?.text ?? "", onto: template) {
            pendingIssue = written
        }
        phase = .choosing
        return [.showPanel]
    }

    func reportFellBack() -> [Effect] {
        result = .empty
        phase = .choosing
        return [.showPanel]
    }

    public func reportTimedOut(id: Int) -> [Effect] {
        guard phase == .translating(id: id), activeCommand?.kind == .report else { return [] }
        return [.cancelConversion] + reportFellBack()
    }

    func openReport(_ url: URL, _ command: Command) -> [Effect] {
        let typed = !draft.isEmpty
        return finish(committing: "") + [.report(.copyScreenshot(panel: typed)), .openLink(url), used(command)]
    }
}

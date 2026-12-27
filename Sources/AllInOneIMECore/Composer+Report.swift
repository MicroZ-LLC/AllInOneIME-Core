import Foundation

public struct ReportHooks {
    public var context: (_ typed: Bool) -> IssueDraft.Context = { _ in IssueDraft.Context() }
    public var usesAI: () -> Bool = { false }
    public var screenshot: (_ typed: Bool) -> ReportScreenshot = { _ in .none }
    public var unsentReports = UnsentReport()
    var progress = ReportProgress.ready

    public init() {}
}

public final class UnsentReport: Sendable {
    private let report = Locked<IssueReport?>(initialState: nil)

    public init() {}

    var kept: IssueReport? { report.withLock { $0 } }
    func keep(_ unsent: IssueReport) { report.withLock { $0 = unsent } }
    func drop() { report.withLock { $0 = nil } }
    func drop(_ settled: IssueReport) { report.withLock { if $0?.message == settled.message { $0 = nil } } }
}

enum ReportProgress: Equatable, Sendable {
    case ready
    case sending
    case failed
    case tooManyToday
    case keptUnsent

    var isFailure: Bool { [.failed, .tooManyToday, .keptUnsent].contains(self) }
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
        case send(IssueReport, id: Int)
    }

    func startReport(_ command: Command, sentence: String) -> Response {
        guard !secureInputActive() else { return .consumed([.updateMarkedText, .notice(messages.secureInputCommand)]) }
        requestCounter += 1
        result = .empty
        searchResults = []
        highlightOverride = nil
        activeCommand = command
        if let unsent = report.unsentReports.kept, sentence.isEmpty || sentence == unsent.sentence {
            pendingIssue = unsent
            report.progress = .keptUnsent
            phase = .choosing
            return .consumed([.updateMarkedText, .showPanel])
        }
        let context = report.context(!draft.isEmpty)
        let template = IssueDraft.template(sentence: sentence, context: context, diagnostics: issueDiagnostics())
        pendingIssue = template
        report.progress = .ready
        guard report.usesAI() else {
            phase = .choosing
            return .consumed([.updateMarkedText, .showPanel])
        }
        let id = requestCounter
        phase = .translating(id: id)
        return .consumed([
            .updateMarkedText, .showPanel, .startCommand(command, input: IssueDraft.prompt(for: template), id: id),
            .report(.deadline(id: id, seconds: IssueDraft.timeout)),
        ])
    }

    public func reportIssue() -> [Effect] {
        startReport(.reportIssue, sentence: "").effects
    }

    var reportChoices: [Choice] {
        guard let issue = pendingIssue else { return [] }
        if case .translating = phase {
            let title = report.progress == .sending ? issue.title : IssueDraft.preview(result.versions.first?.text ?? "", onto: issue).title
            return [Choice(label: "⏎", kind: .sendReport, text: title, isComplete: false)]
        }
        let send = Choice(label: "⏎", kind: .sendReport, text: issue.title, isComplete: true)
        let copy = Choice(label: "", kind: .copyReport, text: "", isComplete: true)
        let github = Choice(label: "", kind: .issue(issue.url), text: "", isComplete: true)
        return report.progress.isFailure ? [send, copy, github] : [send, github]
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

    func commitReport(_ choice: Choice, _ command: Command) -> [Effect] {
        guard let issue = pendingIssue else { return [] }
        guard !secureInputActive() else { return [.notice(messages.secureInputCommand), .showPanel] }
        report.unsentReports.drop(issue)
        switch choice.kind {
        case .sendReport:
            requestCounter += 1
            report.progress = .sending
            highlightOverride = nil
            phase = .translating(id: requestCounter)
            return [.showPanel, .report(.send(issue, id: requestCounter))]
        case .copyReport:
            return finish(committing: "") + [.copy(issue.title + "\n\n" + issue.message.body), .notice(messages.copied), used(command)]
        case let .issue(url):
            return openReport(url, command)
        default:
            return []
        }
    }

    public func isSendingReport(id: Int) -> Bool {
        phase == .translating(id: id) && activeCommand?.kind == .report && report.progress == .sending
    }

    public func reportSent(id: Int) -> [Effect] {
        guard isSendingReport(id: id), let command = activeCommand else { return [] }
        phase = .choosing
        return finish(committing: "") + [used(command)]
    }

    public func reportRefused(_ refused: IssueReport, id: Int) -> [Effect] {
        report.unsentReports.keep(refused)
        return reportNotSent(id: id, tooMany: false)
    }

    public func reportNotSent(id: Int, tooMany: Bool) -> [Effect] {
        guard isSendingReport(id: id) else { return [] }
        report.progress = tooMany ? .tooManyToday : .failed
        phase = .choosing
        return [.showPanel]
    }

    func openReport(_ url: URL, _ command: Command) -> [Effect] {
        let typed = !draft.isEmpty
        return finish(committing: "") + [.report(.copyScreenshot(panel: typed)), .openLink(url), used(command)]
    }
}

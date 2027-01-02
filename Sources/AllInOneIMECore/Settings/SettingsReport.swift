import Foundation

public final class SettingsReport: Sendable {
    public struct Host: Sendable {
        public var diagnostics: @Sendable (Config) -> IssueReport.Diagnostics
        public var context: @Sendable () -> IssueDraft.Context
        public var deliver: @Sendable (IssueReport) async -> ReportOutcome
        public var copy: @Sendable (String) -> Bool
        public var post: @Sendable (URL) -> String?

        public init(
            diagnostics: @escaping @Sendable (Config) -> IssueReport.Diagnostics,
            context: @escaping @Sendable () -> IssueDraft.Context = { IssueDraft.Context() },
            deliver: @escaping @Sendable (IssueReport) async -> ReportOutcome,
            copy: @escaping @Sendable (String) -> Bool,
            post: @escaping @Sendable (URL) -> String?
        ) {
            (self.diagnostics, self.context, self.deliver, self.copy, self.post) = (diagnostics, context, deliver, copy, post)
        }
    }

    struct State {
        var words = ""
        var outcome: ReportOutcome?
        var number = 0
        var sending: Task<Void, Never>?
    }

    private let host: Host
    private let state = Locked(initialState: State())
    private let changedHook = Locked<@Sendable () -> Void>(initialState: {})

    public init(host: Host) { self.host = host }

    var changed: @Sendable () -> Void {
        get { changedHook.withLock { $0 } }
        set { changedHook.withLock { $0 = newValue } }
    }

    var shown: (isSending: Bool, outcome: ReportOutcome?) { state.withLock { ($0.sending != nil, $0.outcome) } }

    func report(_ config: Config, words: String? = nil) -> IssueReport {
        let words = (words ?? state.withLock { $0.words }).trimmingCharacters(in: .whitespacesAndNewlines)
        return IssueDraft.template(sentence: words, context: host.context(), diagnostics: host.diagnostics(config))
    }

    func send(_ words: String, config: Config) {
        let report = report(config, words: words)
        state.withLock { state in
            guard state.sending == nil else { return }
            state.number += 1
            (state.words, state.outcome) = (words, nil)
            let number = state.number
            state.sending = Task { [self] in
                let outcome = await host.deliver(report)
                let isShown = self.state.withLock { state in
                    guard state.number == number else { return false }
                    (state.sending, state.outcome) = (nil, outcome)
                    if case .sent = outcome { state.words = "" }
                    return true
                }
                if isShown { changed() }
            }
        }
    }

    func cancel() {
        state.withLock { state in
            state.sending?.cancel()
            state.number += 1
            (state.words, state.sending, state.outcome) = ("", nil, nil)
        }
    }

    func post(_ words: String, config: Config) -> String? { host.post(report(config, words: words).url) }

    func copy(_ config: Config) -> Bool {
        let report = report(config)
        return host.copy([report.title, report.message.body].filter { !$0.isEmpty }.joined(separator: "\n\n"))
    }
}

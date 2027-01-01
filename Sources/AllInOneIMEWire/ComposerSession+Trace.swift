import AllInOneIMECore
import Foundation

extension ComposerSession {
    private var now: TimeInterval { ProcessInfo.processInfo.systemUptime }
    private var tracePaused: Bool { field.keepsNothing || PasswordManagers.contains(field.app) || !composer.aiAllowed() }

    func traced<Result>(_ key: ReadKey? = nil, _ body: () -> Result) -> Result {
        guard tracedCommits == nil, let trace = host.reportTrace else { return body() }
        let before = ReportTraceState(composer)
        tracedCommits = []
        let result = body(), commits = tracedCommits ?? []
        tracedCommits = nil
        let (after, paused, now) = (ReportTraceState(composer), tracePaused, now)
        if paused { trace.record(.paused, at: now) }
        trace.triggered(before, after, at: now, paused: paused)
        if let key { tracedKey(key, before, trace, paused: paused) }
        if !paused {
            trace.changed(before, after, commits: commits, at: now)
            if before.asking, !after.asking, composer.phase == .choosing { trace.record(.aiFinished, at: now) }
        }
        trace.panel(shown: panelShown, at: now, paused: paused)
        return result
    }

    static func committedLength(_ effect: Composer.Effect) -> Int? {
        switch effect {
        case let .commit(text), let .commitAfterKey(text), let .typeOut(text), let .replaceSelection(text, _): text.count
        default: nil
        }
    }

    private func tracedKey(_ key: ReadKey, _ before: ReportTraceState, _ trace: ReportTraceRecorder, paused: Bool) {
        if case .modifier = key.key { return }
        trace.keyDown()
        if !paused { trace.typed(key.event(modifiers: key.modifiers.subtracting(.sides)), before, at: now) }
    }

    func tracedModifiers(_ change: ModifierChange) {
        host.reportTrace?.modifiers(change.key, down: change.modifiers, at: now, paused: tracePaused)
    }

    func tracedFocus() { host.reportTrace?.focused(field.app, at: now, paused: tracePaused) }
}

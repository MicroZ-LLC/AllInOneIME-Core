import Foundation

extension InputSession {
    func connectReport() {
        composer.report.unsentReports = services.reportTrace.unsent
        composer.report.context = { [weak self] typed in
            guard let self else { return IssueDraft.Context() }
            let trace = services.reportTrace.trace.lines(at: services.uptime(), beforeTrigger: typed)
            return IssueDraft.Context(trace: trace, frontApp: app, problems: services.recentProblems())
        }
        composer.report.usesAI = { [weak self] in
            guard let self else { return false }
            return !nothingLeavesDevice() && composer.aiAllowed()
        }
        composer.report.screenshot = { [weak self] typed in
            guard let self else { return .none }
            return services.reportScreenshot(typed && services.reportTrace.pictureKept)
        }
    }

    func reportStep(_ step: Composer.ReportStep) {
        switch step {
        case let .deadline(id, seconds):
            emit(.startTimer(.reportDraft(id), after: seconds))
        case let .copyScreenshot(panel):
            emit(.platform(.reportPicture(.copy(panel: panel && services.reportTrace.pictureKept))))
        case let .send(report, id):
            log.notice("@reportissue: sending (\(report.message.body.count) chars)")
            tasks.sendReport(report, id: id, keepingUnsentIn: services.reportTrace.unsent, with: services.sendReport)
        }
    }

    func reportAnswered(_ outcome: ReportOutcome, id: Int) {
        log.notice("@reportissue: \(String(describing: outcome))")
        guard outcome != .sent else {
            perform(composer.reportSent(id: id))
            return say(tr("已发送，谢谢你的反馈", "Sent. Thank you for the report"))
        }
        guard !composer.isSendingReport(id: id) else {
            return perform(composer.reportNotSent(id: id, tooMany: outcome == .tooManyToday))
        }
        let command = composer.commandTrigger + Command.reportIssue.name
        say(tr("报告没有发出去，还留着：打 \(command) 可以再发", "The report wasn't sent, but it's kept: type \(command) to send it again"), long: true)
    }

    func reportDraftTimedOut(_ id: Int) {
        if composer.phase == .translating(id: id) { log.notice("@reportissue: the AI's draft took too long, the template instead") }
        perform(composer.reportTimedOut(id: id))
    }

    var traceState: ReportTraceState { ReportTraceState(composer) }

    func traced(_ event: SessionEvent, _ before: ReportTraceState, _ outputs: [SessionOutput]) -> [SessionOutput] {
        let trace = services.reportTrace, now = services.uptime()
        let paused = tracePaused(event)
        let after = traceState
        var outputs = outputs
        if paused { trace.record(.paused, at: now) }
        if trace.triggered(before, after, at: now, paused: paused) {
            outputs.insert(.platform(.reportPicture(.keepPanel)), at: 0)
        }
        switch event {
        case let .key(key, _):
            trace.keyDown()
            if !paused { trace.typed(key, before, at: now) }
        case let .modifiers(change, _):
            trace.modifiers(change.key, down: change.modifiers, at: now, paused: paused)
        case let .focus(info):
            trace.focused(info.app, at: now, paused: paused)
        case let .pick(row) where !paused && before.candidates > 0:
            trace.record(.candidatePicked(row), at: now)
        case let .task(_, .converted(update, _)) where !paused && before.asking && update.isFinal:
            trace.record(.aiFinished, at: now)
        case let .task(_, .failed(error, _)) where !paused && before.asking:
            trace.record(.aiFailed(errorKind(error)), at: now)
        default:
            break
        }
        if !paused { trace.changed(before, after, commits: outputs.compactMap(Self.committed), at: now) }
        for case let .panel(model) in outputs { trace.panel(shown: model != nil, at: now, paused: paused) }
        return outputs
    }

    private func tracePaused(_ event: SessionEvent) -> Bool {
        var told: FieldContext?
        if case let .key(_, context) = event { told = context }
        if case let .modifiers(_, context) = event { told = context }
        if told?.secure == true || field.keepsNothing || nothingLeavesDevice() { return true }
        return !aiAllowedNow(in: (told?.field ?? keyField ?? field).app)
    }

    private static func committed(_ output: SessionOutput) -> Int? {
        switch output {
        case let .commit(text), let .commitAfterKey(text), let .typeOut(text), let .replace(text, _): text.count
        default: nil
        }
    }
}

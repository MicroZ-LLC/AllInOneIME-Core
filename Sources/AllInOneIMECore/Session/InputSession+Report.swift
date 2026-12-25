import Foundation

extension InputSession {
    func connectReport() {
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
        case let .send(message, id):
            sendReport(message, id: id)
        }
    }

    private func sendReport(_ message: ReportMessage, id: Int) {
        guard !nothingLeavesDevice() else {
            log.notice("@reportissue: not sent while secure input is on")
            perform(composer.reportNotSent(id: id, refused: true))
            return say(composer.messages.secureInputCommand)
        }
        log.notice("@reportissue: sending (\(message.body.count) chars)")
        tasks.sendReport(message, id: id, with: services.sendReport)
    }

    func reportAnswered(sent: Bool, id: Int) {
        log.notice("@reportissue: \(sent ? "sent" : "not sent")")
        let inPanel = composer.isSendingReport(id: id)
        perform(sent ? composer.reportSent(id: id) : composer.reportNotSent(id: id))
        if sent {
            say(tr("已发送，谢谢你的反馈", "Sent. Thank you for the report"))
        } else if !inPanel {
            say(tr("报告没有发出去，请再试一次", "The report wasn't sent. Please try again"), long: true)
        }
    }

    func reportDraftTimedOut(_ id: Int) {
        if composer.phase == .translating(id: id) { log.notice("@reportissue: the AI's draft took too long, the template instead") }
        perform(composer.reportTimedOut(id: id))
    }

    struct TraceState {
        var drafting = false
        var composing = false
        var command: Command?
        var candidates = 0
        var highlighted = 0
        var levelTwo = false
        var asking = false
    }

    var traceState: TraceState {
        var asking = false
        if case .translating = composer.phase {
            asking = composer.activeCommand.map { $0.usesAI || $0.kind == .report } ?? true
        }
        return TraceState(drafting: !composer.draft.isEmpty, composing: composer.isComposing, command: composer.draftCommand,
                          candidates: composer.isLevelTwo ? 0 : composer.engineState.candidates.count,
                          highlighted: composer.engineState.highlighted, levelTwo: composer.isLevelTwo, asking: asking)
    }

    func traced(_ event: SessionEvent, _ before: TraceState, _ outputs: [SessionOutput]) -> [SessionOutput] {
        let trace = services.reportTrace, now = services.uptime()
        let paused = tracePaused(event)
        let after = traceState
        var outputs = outputs
        if paused { trace.record(.paused, at: now) }
        if !before.drafting, composer.draft == composer.commandTrigger, trace.triggered(at: now, paused: paused) {
            outputs.insert(.platform(.reportPicture(.keepPanel)), at: 0)
        }
        switch event {
        case let .key(key, _):
            trace.keyDown()
            if !paused { recordKey(key, before, at: now) }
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
        if !paused { recordChanges(before, after, outputs, at: now) }
        for case let .panel(model) in outputs { trace.panel(shown: model != nil, at: now, paused: paused) }
        return outputs
    }

    private func tracePaused(_ event: SessionEvent) -> Bool {
        var told: FieldContext?
        if case let .key(_, context) = event { told = context }
        if case let .modifiers(_, context) = event { told = context }
        if told?.secure == true || nothingLeavesDevice() { return true }
        return !aiAllowedNow(in: (told?.field ?? keyField ?? field).app)
    }

    private func recordKey(_ key: KeyEvent, _ before: TraceState, at now: TimeInterval) {
        let trace = services.reportTrace
        let keyClass = ReportTrace.KeyClass(key)
        trace.record(.key(keyClass), at: now)
        guard before.candidates > 0, !before.levelTwo else { return }
        if keyClass == .space {
            trace.record(.candidatePicked(before.highlighted), at: now)
        } else if keyClass == .digit, let digit = key.characters.first?.wholeNumberValue, (1...before.candidates).contains(digit) {
            trace.record(.candidatePicked(digit - 1), at: now)
        }
    }

    private func recordChanges(_ before: TraceState, _ after: TraceState, _ outputs: [SessionOutput], at now: TimeInterval) {
        let trace = services.reportTrace
        if !before.composing, after.composing { trace.record(.draftOpened, at: now) }
        if before.command == nil, let command = after.command { trace.record(.commandPicked(Self.kindName(command.kind)), at: now) }
        if !before.asking, after.asking { trace.record(.aiStarted, at: now) }
        if after.candidates > 0, after.candidates != before.candidates { trace.record(.candidatesShown(after.candidates), at: now) }
        for output in outputs {
            switch output {
            case let .commit(text), let .commitAfterKey(text), let .typeOut(text), let .replace(text, _):
                trace.record(.commit(text.count), at: now)
            default:
                break
            }
        }
        if before.composing, !after.composing { trace.record(.draftClosed, at: now) }
    }

    static func kindName(_ kind: Command.Kind) -> String {
        switch kind {
        case .convert: return "convert"
        case .generate: return "generate"
        case .terminal: return "terminal"
        case .search: return "search"
        case .run: return "run"
        case .agents: return "agents"
        case .settings: return "settings"
        case .note: return "note"
        case .reminder: return "reminder"
        case .link: return "link"
        case .message: return "message"
        case .report: return "report"
        case .snippet: return "snippet"
        }
    }
}

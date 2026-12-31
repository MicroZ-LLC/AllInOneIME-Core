import Foundation

extension PanelPresenter {
    func reportRow(_ choice: Composer.Choice, _ composer: Composer) -> PanelModel.Row {
        switch choice.kind {
        case .copyReport:
            return PanelModel.Row(
                label: choice.label, text: t.tr("复制报告", "Copy the report"),
                comment: t.tr("用别的方式发给我们", "to send it another way"), kind: .translation)
        case .issue:
            return PanelModel.Row(
                label: choice.label, text: t.tr("在 GitHub 上公开提交", "Post it publicly on GitHub"),
                comment: t.tr("要有 GitHub 账号", "needs a GitHub account"), kind: .translation)
        default:
            return sendReportRow(choice, composer)
        }
    }

    private func sendReportRow(_ choice: Composer.Choice, _ composer: Composer) -> PanelModel.Row {
        let sending = composer.report.progress == .sending
        let lines: [String]
        if case .translating = composer.phase, !sending, let issue = composer.pendingIssue {
            lines = IssueDraft.preview(composer.result.versions.first?.text ?? "", onto: issue).lines
        } else {
            lines = composer.pendingIssue?.written.map { IssueDraft.firstLines(of: $0) } ?? []
        }
        let text =
            !choice.text.isEmpty
            ? choice.text
            : choice.isComplete || sending || composer.pendingIssue?.sentence.isEmpty == true
                ? t.tr("（没有写说明）", "(nothing written)") : t.tr("正在写标题…", "Writing the title…")
        return PanelModel.Row(
            label: terms.enter, text: text, comment: t.tr("发给我们", "send to us"),
            kind: .translation, isComplete: choice.isComplete, icon: composer.activeCommand.map(IconToken.command),
            secondLine: lines.isEmpty ? nil : lines.joined(separator: " · "))
    }

    func reportPanel(_ model: inout PanelModel, _ composer: Composer) {
        let enter = terms.enter
        let back = PanelModel.Hint("Esc", t.tr("返回", "back"))
        if case .translating = composer.phase {
            model.hints = [back]
            guard composer.report.progress != .sending else {
                model.status = .loading(t.tr("正在发送…", "Sending…"))
                model.footer = t.tr("正在发送… · Esc 返回，在后台继续发送", "Sending… · Esc back, it goes on in the background")
                return
            }
            model.status = .loading(t.tr("\(modelName) 在写问题报告…", "\(modelName) is writing the report…"))
            model.note = t.tr("按 \(enter) 之前，报告不会发给我们", "Nothing is sent to us as a report until you press \(enter)")
            model.footer = t.tr("\(enter) 写好后发送 · Esc 返回", "\(enter) sends it once written · Esc back")
            return
        }
        guard let issue = composer.pendingIssue else { return }
        chosenReportWay(&model, composer, issue, back)
    }

    private func chosenReportWay(_ model: inout PanelModel, _ composer: Composer, _ issue: IssueReport, _ back: PanelModel.Hint) {
        let enter = terms.enter, choices = composer.choices
        let sentAlong = linesBelowTheRow(issue) + issue.filledIn(t)
        switch choices.indices.contains(composer.highlighted) ? choices[composer.highlighted].kind : .sendReport {
        case .issue:
            model.status = .list(
                t.tr(
                    "按 \(enter) 打开 GitHub，在那里提交后所有人都能看到。会一起填上：",
                    "\(enter) opens GitHub; once you submit it there, everyone can see it. Filled in:"), items: sentAlong)
            model.note = reportScreenshotLine(composer.report.screenshot(!composer.draft.isEmpty))
            model.hints = [PanelModel.Hint(enter, t.tr("在 GitHub 打开", "open on GitHub")), back]
            model.footer = t.tr("\(enter) 在浏览器打开，在 GitHub 上点提交 · Esc 返回", "\(enter) open in the browser, submit it on GitHub · Esc back")
        case .copyReport:
            model.status = .error(
                t.tr(
                    "没有发出去。按 \(enter) 复制报告，用别的方式发给我们。",
                    "It wasn't sent. Press \(enter) to copy the report and send it another way."))
            model.hints = [PanelModel.Hint(enter, t.tr("复制", "copy")), back]
            model.footer = t.tr("\(enter) 复制 · Esc 返回", "\(enter) copy · Esc back")
        default:
            model.status = sendStatus(composer.report.progress, sentAlong)
            if issue.sentence.isEmpty || composer.report.progress == .keptUnsent {
                let command = composer.commandTrigger + Command.reportIssue.name
                model.note = t.tr("想说明哪里不对：打 \(command) 再写一句话", "To say what went wrong: type \(command) and a sentence")
            }
            model.hints = [PanelModel.Hint(enter, t.tr("发送", "send")), back]
            model.footer = t.tr("\(enter) 发送 · ↑↓ 选别的方式 · Esc 返回", "\(enter) send · ↑↓ another way · Esc back")
        }
        model.footer += model.note.map { " · " + $0 } ?? ""
    }

    private func linesBelowTheRow(_ issue: IssueReport) -> [String] {
        let lines = issue.written.map { IssueDraft.firstLines(of: $0, limit: .max).dropFirst(3) } ?? []
        let shown = 20
        guard lines.count > shown else { return Array(lines) }
        return lines.prefix(shown) + [t.tr("…还有 \(lines.count - shown) 行", "… and \(lines.count - shown) more lines")]
    }

    private func sendStatus(_ progress: ReportProgress, _ sentAlong: [String]) -> PanelModel.Status {
        let enter = terms.enter
        switch progress {
        case .failed:
            return .error(
                t.tr(
                    "没有发出去。检查网络后按 \(enter) 再试，或用下面的方式。",
                    "It wasn't sent. Check the network and press \(enter) to try again, or use a way below."))
        case .keptUnsent:
            return .list(
                t.tr(
                    "上次没有发出去。按 \(enter) 再发，只发给我们，不公开，不带截图。会一起发送：",
                    "It wasn't sent last time. \(enter) sends it again, only to us, with no screenshot. Sent along:"), items: sentAlong)
        case .tooManyToday:
            return .error(
                t.tr(
                    "没有发出去：今天收到的报告太多了。请明天再发，或用下面的方式。",
                    "It wasn't sent: too many reports today. Send it tomorrow, or use a way below."))
        default:
            return .list(
                t.tr(
                    "按 \(enter) 只发给我们，不公开，不带截图。会一起发送：",
                    "\(enter) sends this only to us, not in public, with no screenshot. Sent along:"), items: sentAlong)
        }
    }

    func reportScreenshotLine(_ screenshot: ReportScreenshot) -> String? {
        let paste = terms.command("V")
        switch screenshot {
        case .panel, .window:
            return t.tr(
                "截图已复制：在 GitHub 页面上按 \(paste)（会替换剪贴板）", "Screenshot copied: press \(paste) on the GitHub page (it replaces the clipboard)")
        case .notAllowed:
            return t.tr("没有截图：没有屏幕录制权限", "No screenshot: screen recording isn't allowed")
        case .none:
            return nil
        }
    }
}

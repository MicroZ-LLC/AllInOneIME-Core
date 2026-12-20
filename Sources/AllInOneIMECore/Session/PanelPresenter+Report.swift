import Foundation

extension PanelPresenter {
    func reportRow(_ choice: Composer.Choice, _ composer: Composer) -> PanelModel.Row {
        let lines: [String]
        if case .translating = composer.phase {
            lines = IssueDraft.preview(composer.result.versions.first?.text ?? "").lines
        } else {
            lines = composer.pendingIssue?.written.map { IssueDraft.firstLines(of: $0) } ?? []
        }
        let text = !choice.text.isEmpty ? choice.text
            : choice.isComplete ? t.tr("（标题在 GitHub 上写）", "(write the title on GitHub)") : t.tr("正在写标题…", "Writing the title…")
        return PanelModel.Row(label: terms.enter, text: text, comment: t.tr("在 GitHub 上新建问题", "new issue on GitHub"),
                              kind: .translation, isComplete: choice.isComplete, icon: composer.activeCommand.map(IconToken.command),
                              secondLine: lines.isEmpty ? nil : lines.joined(separator: " · "))
    }

    func reportPanel(_ model: inout PanelModel, _ composer: Composer) {
        let enter = terms.enter, nothingSent = t.tr("在 GitHub 上点「Submit」之前，什么都不会发送", "Nothing is sent until you click Submit on GitHub")
        let screenshot = reportScreenshotLine(composer.report.screenshot(!composer.draft.isEmpty))
        let back = PanelModel.Hint("Esc", t.tr("返回", "back"))
        if case .translating = composer.phase {
            model.status = .loading(t.tr("\(modelName) 在写问题报告…", "\(modelName) is writing the report…"))
            model.note = nothingSent
            model.hints = [back]
            model.footer = t.tr("\(enter) 写好后在浏览器打开 · Esc 返回", "\(enter) opens it in the browser once written · Esc back")
            return
        }
        if let issue = composer.pendingIssue {
            model.status = .list(t.tr("在 GitHub 上点「Submit」之前，什么都不会发送。会一起填进去：",
                                      "Nothing is sent until you click Submit on GitHub. Also filled in:"), items: issue.filledIn(t))
        }
        model.note = screenshot
        model.hints = [PanelModel.Hint(enter, t.tr("在 GitHub 打开", "open on GitHub")), back]
        model.footer = t.tr("\(enter) 在浏览器打开，在 GitHub 上点提交 · Esc 返回", "\(enter) open in the browser, submit it on GitHub · Esc back")
            + (screenshot.map { " · " + $0 } ?? "")
    }

    func reportScreenshotLine(_ screenshot: ReportScreenshot) -> String? {
        let paste = terms.command("V")
        switch screenshot {
        case .panel, .window:
            return t.tr("截图已复制：在 GitHub 页面上按 \(paste)（会替换剪贴板）", "Screenshot copied: press \(paste) on the GitHub page (it replaces the clipboard)")
        case .notAllowed:
            return t.tr("没有截图：没有屏幕录制权限", "No screenshot: screen recording isn't allowed")
        case .none:
            return nil
        }
    }
}

import Foundation

extension SettingsSchema {
    mutating func troubleshoot() -> SettingsDocument.Section {
        SettingsDocument.Section(
            id: Self.assistantSection, title: tr("排查问题", "Troubleshoot"), fields: assistantFields() + reportFields())
    }

    mutating func reportFields() -> [Field] {
        guard let report else { return [] }
        var fields: [Field] = []
        let (store, shown) = (store, report.shown)
        var send = Field(
            id: "report.send", kind: .button, label: tr("报告问题", "Report an Issue"),
            help: tr(
                "按「发送」只发给我们，不公开，不带截图。在那之前什么都不会发出去。",
                "Send sends this only to us, not in public, with no screenshot. Nothing is sent before that."))
        send.placeholder = tr(
            "哪里不对？写一两句，什么语言都行（可不填）", "What went wrong? A sentence or two, in any language (optional)")
        let actions = [SettingsAction.sendReport, SettingsAction.postReport]
        (send.actions, send.textActions) = (shown.isSending ? actions + [SettingsAction.cancel] : actions, actions)
        (send.running, send.status) = (shown.isSending ? true : nil, shown.outcome.map(Self.text))
        answer(send.id) { action in
            switch action.name {
            case SettingsAction.sendReport: report.send(action.value?.string ?? "", config: store.config)
            case SettingsAction.postReport: return report.post(action.value?.string ?? "", config: store.config)
            default: report.cancel()
            }
            return nil
        }
        add(send, to: &fields)
        var contents = Field(id: "report.contents", kind: .items, label: tr("会一起发送", "Sent along"))
        contents.actions = [SettingsAction.copyReport]
        let lines = report.report(config).filledIn(InterfaceWords(language: UIText.language))
        contents.items = [
            SettingsDocument.Item(
                id: "lines", title: tr("这台电脑和设置（没有你打的字）", "This PC and your settings (nothing you typed)"),
                detail: lines.joined(separator: "\n"), actions: [])
        ]
        answer(contents.id) { _ in report.copy(store.config) ? nil : tr("没有复制成功", "It couldn't be copied") }
        add(contents, to: &fields)
        return fields
    }

    private static func text(_ outcome: ReportOutcome) -> String {
        switch outcome {
        case .sent: tr("已发送，谢谢你的反馈", "Sent. Thank you for the report")
        case .notSent:
            tr(
                "没有发出去。检查网络后再试，或复制报告用别的方式发给我们。",
                "It wasn't sent. Check the network and try again, or copy the report and send it another way.")
        case .tooManyToday:
            tr(
                "没有发出去：今天收到的报告太多了。请明天再发，或复制报告用别的方式发给我们。",
                "It wasn't sent: too many reports today. Send it tomorrow, or copy the report and send it another way.")
        }
    }
}

extension SettingsService {
    public var report: SettingsReport? {
        get { hooks.withLock { $0.report } }
        set {
            newValue?.changed = { [weak self] in self?.statusesChanged() }
            hooks.withLock { $0.report = newValue }
        }
    }
}

import Foundation

public enum CommandExample {
    public static func of(_ command: Command) -> PluginSample {
        if let preset = command.preset {
            return preset == .improve
                ? sample(tr("明天我可能来不了了不好意思", "sorry cant make it tomorrow"), tr("不好意思，明天我可能来不了。", "Sorry, I can't make it tomorrow."))
                : sample(tr("明天见", "See you tomorrow"), tr("See you tomorrow", "明天见"))
        }
        switch command {
        case .question: return sample(tr("光速是多少", "how fast is light"), tr("约每秒 30 万公里。", "About 300,000 km per second."))
        case .agent: return sample(tr("把失败的测试修好", "fix the failing test"), UIText.summary(command))
        case .open: return sample(tr("预算", "budget"), tr("预算 2027.xlsx", "Budget 2027.xlsx"))
        case .reply: return sample(tr("说周五可以", "say Friday works"), tr("周五可以，到时候见。", "Friday works for me. See you then."))
        case .note: return sample(tr("车停在 B2 层 14 号", "parked on level B2, spot 14"), UIText.summary(command))
        case .reminder:
            return sample(tr("明天 9 点交周报", "send the report tomorrow at 9"), tr("明天 09:00 · 交周报", "Tomorrow 9:00 · send the report"))
        case .js: return sample("23 * 17", "391")
        case .tasks: return sample("", tr("修好失败的测试 · 已完成", "Fix the failing test · Done"))
        case .imessage: return sample(tr("小林 我到楼下了", "Alex I'm downstairs"), tr("发给小林：我到楼下了", "Send to Alex: I'm downstairs"))
        case .stats: return sample("", tr("这周打了 12,480 个字", "12,480 characters this week"))
        default: return sample("", UIText.summary(command))
        }
    }

    public static func of(_ command: CustomCommand) -> PluginSample {
        let text = tr("你打的文字", "your text", key: "commandExample.text")
        switch command.type {
        case .snippet: return sample("", command.text ?? "")
        case .suggestions: return sample("", UIText.customKind(command))
        case .link:
            guard let url = LinkTemplate.url(command.url ?? "", input: text) else { return sample(text, UIText.customKind(command)) }
            let shown = url.absoluteString.removingPercentEncoding ?? url.absoluteString
            return sample(text, tr("会打开 \(shown)", "Would open \(shown)"))
        case .prompt: return sample(text, tr("AI 按你的指令写的结果", "What the AI writes from your instruction"))
        case .run, .terminal: return sample(text, UIText.customKind(command))
        }
    }

    private static func sample(_ typed: String, _ result: String) -> PluginSample { PluginSample(typed: typed, result: result) }
}

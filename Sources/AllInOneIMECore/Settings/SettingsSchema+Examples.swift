import Foundation

extension SettingsSchema {
    static func value(of command: CustomCommand) -> AIConfig.JSONValue? {
        (try? JSONEncoder().encode(command)).flatMap { try? OutsideJSON.object(with: $0) }.flatMap(AIConfig.JSONValue.init)
    }

    var commandExamples: [SettingsDocument.Choice]? {
        guard platform == .windows else { return nil }
        let input = CustomCommand.placeholder
        let commands = [
            CustomCommand(
                name: "sig", type: .snippet, summary: tr("邮件签名", "Email signature"),
                text: "Best,\n" + NSFullUserName() + "\n{cursor}"),
            CustomCommand(
                name: "meet", type: .snippet, summary: tr("会议链接", "Meeting link"), text: "https://zoom.us/j/1234567890"),
            CustomCommand(name: "today", type: .snippet, summary: tr("今天的日期", "Today's date"), text: "{date}"),
            CustomCommand(
                name: "ja", type: .prompt, summary: tr("翻译成日语", "Translate to Japanese"),
                prompt: "Translate the user's text into natural Japanese. Reply with the translation only."),
            CommandExamples.python,
            CustomCommand(
                name: "node", type: .run, summary: tr("运行 Node.js", "Run Node.js"), argv: ["node", "-p", input]),
            CustomCommand(
                name: "google", type: .link, summary: tr("用 Google 搜索", "Search with Google"),
                url: "https://www.google.com/search?q=" + input),
            CustomCommand(
                name: "sh", type: .terminal, summary: tr("在终端窗口运行", "Run in a terminal"), argv: ["cmd", "/k", input]),
            CustomCommand(
                name: "jira", type: .suggestions, summary: tr("Jira 问题", "Jira issues"), argv: [#"~\bin\jira-list.ps1"#],
                prefix: "JIRA-", insert: CustomCommand.InsertPreset.title.insert),
        ]
        return commands.compactMap { command in
            Self.value(of: command).map {
                SettingsDocument.Choice(
                    value: $0, label: command.shownName(trigger: config.commandPrefix) + " · " + (command.summary ?? ""))
            }
        }
    }
}

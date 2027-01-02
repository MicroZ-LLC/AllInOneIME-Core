import Foundation

extension InterfaceWords {
    public var pluginLanguage: Language { chinese ? .chinese : .english }

    public func name(_ key: ActionKey, terms: PlatformTerms = Platform.current.terms) -> String {
        switch key {
        case .enter: return terms.enter
        case .optionTap: return tr("单按 \(terms.actionTap)", "Tap \(terms.actionTap)")
        case .optionSpace:
            return terms.keyStyle == .symbols ? tr("⌥空格", "⌥Space") : terms.shortcut(terms.roles.actionTap, tr("空格", "Space"))
        case .space: return tr("空格", "Space")
        case let .shortcut(key): return terms.name(key, space: tr("空格", "Space"))
        }
    }

    public func name(_ language: Language) -> String { language.name(in: self.language) }

    public func name(_ language: OutputLanguage) -> String { language.name(in: self.language) }

    public func name(_ language: OutputLanguage, typing chinese: ChineseCharacters) -> String {
        language.name(in: self.language, typing: chinese)
    }

    public func name(_ style: RewriteStyle) -> String { style.name(in: language) }

    public func summary(_ style: RewriteStyle) -> String { style.summary(in: language) }

    public func action(input: Language, config: Config) -> String {
        action(config.improveTranslates ? WritingMode.both : .improve, input: input, config: config)
    }

    public func action(_ mode: WritingMode, input: Language, config: Config, text: String? = nil) -> String {
        let plan = WritingPlan.make(mode, input: text.map(config.writtenLanguage(of:)) ?? config.typedLanguage(input), config: config)
        var parts: [String] = []
        let targets = ([plan.versions].compactMap { $0 }.filter { $0 != plan.input }) + plan.translations
        if !targets.isEmpty {
            let names = targets.map { name($0, typing: config.typedChinese) }.joined(separator: tr("、", ", "))
            parts.append(tr("翻译成\(names)", "translate to \(names)"))
        } else if plan.versions != nil {
            parts.append(tr("润色", "polish"))
        }
        if !plan.styles.isEmpty { parts.append(tr("改写", "rewrite")) }
        return parts.joined(separator: " / ")
    }

    public func summary(_ command: Command, terms: PlatformTerms = Platform.current.terms) -> String {
        if let plugin = command.plugin {
            return plugin.manifest.summary?.text(in: self) ?? tr("插件", "Plugin")
        }
        if let row = command.snippetRowText {
            return command.bundle.map { row + " · " + tr("来自 \($0)", "From \($0)") } ?? row
        }
        if let custom = command.custom { return custom.summary ?? customKind(custom, terms: terms) }
        if let script = command.script { return summary(script) }
        let agentName = UIText.agentName, paste = terms.paste
        if let preset = command.preset {
            if let summary = command.presetSummary { return summary }
            return preset == .improve
                ? tr("润色：同一种语言的几种说法", "Polish: a few ways to say it in the same language")
                : UIText.magicChord != nil
                    ? tr("翻译成你加的语言", "Translate into your languages")
                    : UIText.triggered(tr("翻译成你加的语言；和 @improve 一起写就翻译加润色", "Translate into your languages; with @improve, both"))
        }
        switch command {
        case .question: return tr("提问，答案可以直接上屏", "Ask a question; insert the answer")
        case .reply: return tr("回复对方：\(paste) 粘贴消息或截图", "Reply: paste their message or a screenshot with \(paste)")
        case .agent: return tr("交给 \(agentName) 去做", "Hand it to \(agentName)")
        case .open: return tr("找文件、文件夹或 App 并打开", "Find a file, folder or app and open it")
        case .tasks: return tr("后台 Claude 任务的进度和回复", "Background Claude tasks: progress and replies")
        case .settings: return tr("打开设置", "Open the settings")
        case .note: return tr("存一条笔记到\(UIText.afterChineseWord(noteDestinationName))", "Save a note to \(noteDestinationName)")
        case .reminder: return tr("加到提醒事项，时间直接写在里面", "Add to Reminders; write the time in it")
        case .js: return tr("运行 JavaScript，结果可以直接上屏", "Run JavaScript; insert the result")
        case .imessage: return tr("发 iMessage：选联系人，写好后确认再发", "Send an iMessage: pick someone, write, confirm")
        case .reportIssue: return tr("报告问题：发给我们，附上版本等信息", "Report a problem to us, with your versions and settings")
        case .stats: return WeekStatsWords(language: language).commandSummary
        case .lockKeyboard: return tr("擦键盘用，按住鼠标 3 秒解锁", "To clean it; hold the mouse for 3 seconds to unlock")
        default: return ""
        }
    }

    public func summary(_ script: ScriptCommand, status: String? = nil) -> String {
        let group = (script.group ?? "").isEmpty || script.group == script.title ? "" : " · " + script.group!
        let raycast = script.source == .raycast ? tr("（Raycast）", " (Raycast)") : ""
        return script.title + group + raycast + (status.map { " · " + $0 } ?? "")
    }

    public func summary(_ command: Command, status: String?, terms: PlatformTerms = Platform.current.terms) -> String {
        command.script.map { summary($0, status: status) } ?? summary(command, terms: terms)
    }

    public func placeholders(_ script: ScriptCommand) -> String {
        script.arguments.enumerated().map { index, argument in
            (argument.placeholder.isEmpty ? "$\(index + 1)" : argument.placeholder) + (argument.optional ? tr("（可选）", " (optional)") : "")
        }.joined(separator: ", ")
    }

    public func customKind(_ custom: CustomCommand, terms: PlatformTerms = Platform.current.terms) -> String {
        let program = custom.argv?.first.map { ($0 as NSString).lastPathComponent } ?? ""
        switch custom.type {
        case .prompt: return tr("自定义 AI 指令", "Your own AI instruction")
        case .run: return tr("运行 ", "Run ") + program
        case .terminal:
            return (terms.terminal == .terminalApp ? tr("在终端运行 ", "Run in Terminal: ") : tr("在终端运行 ", "Run in a terminal: "))
                + program
        case .link: return tr("在浏览器打开 ", "Open in the browser: ") + (LinkTemplate.host(custom.url) ?? "")
        case .snippet: return tr("插入文字", "Insert text")
        case .suggestions:
            let prefix = custom.prefix ?? ""
            return tr("打 \(prefix) 时给出建议", "Suggestions after \(prefix)")
        }
    }

    public func action(
        _ command: Command, input: Language, config: Config, draft: String = "",
        terms: PlatformTerms = Platform.current.terms, text: String? = nil, commands: [Command]? = nil
    ) -> String {
        if command.plugin != nil, command.kind == .run { return tr("运行插件", "run the plugin") }
        if let script = command.script {
            if script.output == .list { return tr("选中这一项", "pick") }
            let run = script.background ? tr("在后台运行", "run in the background") : tr("运行", "run")
            return script.arguments.isEmpty || placeholders(script) == "$1"
                ? run : run + tr("（\(placeholders(script))）", " (\(placeholders(script)))")
        }
        if command.kind == .link { return tr("在浏览器打开", "open in the browser") }
        switch command.custom?.type {
        case .prompt?: return tr("AI 生成", "generate")
        case .run?: return tr("运行", "run")
        case .terminal?: return terms.terminal == .terminalApp ? tr("在终端运行", "run in Terminal") : tr("在终端运行", "run in a terminal")
        case .snippet?: return tr("插入文字", "Insert text")
        case .link?, .suggestions?, nil: break
        }
        if let preset = command.preset {
            let other = commands.map { Command.preset(preset.other, in: $0)?.name } ?? config.offeredPresetName(preset.other)
            return action(
                WritingMode.parse(
                    command, draft, improveTranslates: config.improveTranslates, trigger: config.triggerWhileOn,
                    offered: other
                ).mode, input: input, config: config, text: text)
        }
        switch command {
        case .question: return tr("提问", "ask")
        case .reply: return tr("写三条回复", "write three replies")
        case .agent:
            let agent = config.agent.displayName(custom: config.agentCommand)
            if config.agentRunsInBackground {
                return tr("交给 \(agent) 在后台做", "hand it to \(agent) in the background")
            }
            return terms.terminal == .terminalApp
                ? tr("在终端打开 \(agent)", "open \(agent) in Terminal")
                : tr("在终端打开 \(agent)", "open \(agent) in a terminal")
        case .open: return tr("搜索并打开", "search and open")
        case .tasks: return tr("查看后台任务", "show the background tasks")
        case .settings: return tr("打开设置", "open the settings")
        case .note: return tr("存到\(UIText.afterChineseWord(noteDestinationName))", "save to \(noteDestinationName)")
        case .reminder: return tr("看一下再加到提醒事项", "check, then add to Reminders")
        case .js: return tr("运行 JavaScript", "run JavaScript")
        case .imessage: return tr("确认后发送", "check, then send")
        case .reportIssue: return tr("看一下再发给我们", "check, then send it to us")
        case .stats: return WeekStatsWords(language: language).openStats
        case .lockKeyboard: return tr("锁住", "lock it")
        default: return ""
        }
    }

    public func when(_ reminder: ReminderDraft, now: Date = Platform.current.clock.now) -> String {
        reminder.when(now: now, language: language, clock24: UIText.clock24 ?? ReminderDraft.systemUses24HourClock)
    }

    public var noteDestinationName: String {
        UIText.scopedInterface?.noteDestinationName ?? UIText.noteDestinationState.withLock { $0 } ?? tr("备忘录", "Notes")
    }

    public func answerLabel(_ command: Command?) -> String {
        if command?.kind == .run { return command?.plugin.map { UIText.commandPrefix + $0.name } ?? tr("输出", "output") }
        if command == .reply { return "" }
        return command == .agent ? UIText.agentName : tr("回答", "answer")
    }

    public func ago(_ date: Date, now: Date = Platform.current.clock.now) -> String {
        RelativeTime.ago(date, now: now, language: language, style: .short)
    }
}

extension UIText {
    public static var pluginLanguage: Language { words.pluginLanguage }

    public static func name(_ key: ActionKey) -> String { words.name(key) }

    public static func pickerName(_ key: ActionKey, terms: PlatformTerms = Platform.current.terms) -> String {
        guard key == .enter else { return words.name(key, terms: terms) }
        return terms.keyStyle == .symbols ? tr("⏎ 回车", "⏎ Return") : tr("Enter 键", "Enter")
    }

    public static func howToPress(_ key: ActionKey) -> String {
        switch key {
        case .enter: return tr("按 ⏎", "press Return")
        case .optionTap: return tr("单按 ⌥", "tap ⌥")
        case .optionSpace: return tr("按 ⌥空格", "press ⌥Space")
        case .space: return tr("按空格", "press Space")
        case let .shortcut(key): return tr("按 \(key.name)", "press \(key.name)")
        }
    }

    public static func name(_ provider: Provider) -> String {
        switch provider {
        case .openai: return tr("兼容 OpenAI 的服务", "OpenAI-compatible API")
        case .hosted: return tr("AllInOneIME 云（登录即用）", "AllInOneIME Cloud (sign in)")
        case .apple: return tr("Apple Intelligence（本机）", "Apple Intelligence (on this Mac)")
        default: return provider.displayName
        }
    }

    public static func reason(_ availability: AppleModelAvailability) -> String {
        switch availability {
        case .available: return ""
        case .unsupportedSystem: return tr("需要 macOS 26", "needs macOS 26")
        case .deviceNotEligible: return tr("这台 Mac 不支持", "not supported on this Mac")
        case .appleIntelligenceNotEnabled: return tr("未打开", "turned off")
        case .modelNotReady: return tr("模型还没准备好", "model not ready")
        }
    }

    public static func name(_ language: Language) -> String { words.name(language) }

    public static func name(_ language: OutputLanguage) -> String { words.name(language) }

    public static func name(_ language: OutputLanguage, typing chinese: ChineseCharacters) -> String {
        words.name(language, typing: chinese)
    }

    public static func name(_ style: RewriteStyle) -> String { words.name(style) }

    public static func summary(_ style: RewriteStyle) -> String { words.summary(style) }

    public static func action(input: Language, config: Config) -> String { words.action(input: input, config: config) }

    public static func action(_ mode: WritingMode, input: Language, config: Config) -> String {
        words.action(mode, input: input, config: config)
    }

    public static func summary(_ command: Command) -> String { words.summary(command) }

    public static func summary(_ script: ScriptCommand, status: String? = nil) -> String { words.summary(script, status: status) }

    public static func summary(_ command: Command, status: String?) -> String { words.summary(command, status: status) }

    public static func placeholders(_ script: ScriptCommand) -> String { words.placeholders(script) }

    public static func describe(_ problem: ScriptCommand.Problem, file: URL) -> String {
        switch problem {
        case let .missing(key): return tr("缺少 \(key)", "\(key) is missing")
        case let .newerProtocol(version):
            return tr(
                "要更新版的 AllInOneIME（协议版本 \(version)，这一版支持 \(ScriptCommand.protocolVersion)）",
                "Needs a newer AllInOneIME (protocol \(version); this one speaks \(ScriptCommand.protocolVersion))")
        case let .badValue(key, value): return tr("\(key) 的值用不了：\(value)", "\(key) can't be “\(value)”")
        case let .badArgument(n):
            return tr(
                "argument\(n) 读不懂（要是 JSON，前面的参数也要有）",
                "argument\(n) can't be read (it must be JSON, after the ones before it)")
        case .notRunnable: return tr("不能运行：没有执行权限，第一行也不是 #!", "Can't be run: not executable, and no #! line")
        case .noName: return tr("文件名里没有英文字母，做不了命令名", "No letter in the file name to name the command")
        case .notForMac: return tr("不是给 macOS 用的（platform）", "Not for macOS (platform)")
        case let .badBundle(problem):
            switch problem {
            case .notJSON: return tr("extension.json 不是 JSON 对象", "extension.json isn't a JSON object")
            case .badName: return tr("扩展包的 name 只能用字母、数字、- 和 _", "The bundle's name must be letters, digits, - or _")
            case .noCommands: return tr("extension.json 里没有命令", "extension.json names no commands")
            case .badPreference: return tr("有一个偏好设置没有 name，或者 type 不认识", "A preference has no name, or a type this app doesn't know")
            case .tooLarge: return tr("extension.json 太大（超过 4 MB）", "extension.json is larger than 4 MB")
            }
        case .brokenLink: return tr("这个替身（符号链接）指向的东西不在了", "A link to something that isn't there")
        case .notExecutable:
            return tr(
                "没有执行权限：聚焦找到的文件夹里只载入可执行的脚本（chmod +x，或者添加这个文件夹）",
                "Not executable: from a folder Spotlight found, only executable scripts load (chmod +x, or add the folder)")
        case .quarantined:
            return tr(
                "是从网上下载的：聚焦找到的文件夹里不载入这样的脚本（要用就添加这个文件夹）",
                "Downloaded from the internet: not loaded from a folder Spotlight found (add the folder to use it)")
        case .bundleTaken: return tr("已经有一个同名的扩展包", "Another bundle with this name is loaded")
        case let .nameTaken(taken, owner):
            let name = UIText.commandPrefix + taken
            switch owner {
            case .builtIn: return tr("\(name) 是内置命令的名字", "\(name) is a built-in command")
            case .plugin: return tr("\(name) 是一个插件的名字", "\(name) is a plugin's name")
            case .custom: return tr("\(name) 是一个自定义命令的名字", "\(name) is one of your custom commands")
            case let .command(id):
                return tr("这个名字已经给了 \(id)（先找到的生效）", "The name is taken by \(id), found first")
            case let .snippet(id):
                return tr("这个名字已经给了片段 \(id)（先找到的生效）", "The name is taken by the snippet \(id), found first")
            }
        }
    }

    public static func name(_ output: ScriptCommand.Output) -> String {
        switch output {
        case .insert: return tr("上屏", "insert")
        case .show: return tr("显示", "show")
        case .list: return tr("列表", "list")
        case .silent: return tr("提示", "notice")
        }
    }

    public static func customKind(_ custom: CustomCommand) -> String { words.customKind(custom) }

    public static func name(_ color: IconToken.Color) -> String {
        switch color {
        case .red: return tr("红色", "Red")
        case .orange: return tr("橙色", "Orange")
        case .yellow: return tr("黄色", "Yellow")
        case .green: return tr("绿色", "Green")
        case .mint: return tr("薄荷绿", "Mint")
        case .teal: return tr("水鸭蓝", "Teal")
        case .cyan: return tr("青色", "Cyan")
        case .blue: return tr("蓝色", "Blue")
        case .indigo: return tr("靛蓝", "Indigo")
        case .purple: return tr("紫色", "Purple")
        case .pink: return tr("粉色", "Pink")
        case .brown: return tr("棕色", "Brown")
        case .gray: return tr("灰色", "Gray")
        case let .grayscale(white): return String(format: "%.0f%%", white * 100)
        case let .rgb(red, green, blue): return String(format: "#%02X%02X%02X", red, green, blue)
        }
    }

    public static func action(_ command: Command, input: Language, config: Config, draft: String = "") -> String {
        words.action(command, input: input, config: config, draft: draft)
    }

    public static func when(_ reminder: ReminderDraft, now: Date = Platform.current.clock.now) -> String {
        words.when(reminder, now: now)
    }

    public static var clock24: Bool? {
        get { clock24State.withLock { $0 } }
        set { clock24State.withLock { $0 = newValue } }
    }

    public static var agentName: String {
        get { scopedInterface?.agentName ?? agentNameState.withLock { $0 } }
        set {
            if let scoped = scopedInterface {
                scoped.agentName = newValue
                return
            }
            agentNameState.withLock { $0 = newValue }
        }
    }

    public static var noteDestinationName: String {
        get { words.noteDestinationName }
        set {
            if let scoped = scopedInterface {
                scoped.noteDestinationName = newValue
                return
            }
            noteDestinationState.withLock { $0 = newValue }
        }
    }

    public static var commandTrigger: String {
        get { scopedCommandTrigger ?? scopedInterface?.commandTrigger ?? commandTriggerState.withLock { $0 } }
        set {
            if let scoped = scopedInterface {
                scoped.commandTrigger = newValue
                return
            }
            commandTriggerState.withLock { $0 = newValue }
        }
    }

    @TaskLocal public static var scopedCommandTrigger: String?

    public static var commandPrefix: String { magicChord == nil ? commandTrigger : "" }

    public static func triggered(_ text: String) -> String { triggered(text, trigger: commandTrigger, chord: magicChord) }

    static func triggered(
        _ text: String, trigger: String, chord: KeyShortcut?,
        terms: PlatformTerms = Platform.current.terms
    ) -> String {
        guard let chord else { return triggered(text, trigger: trigger) }
        return triggered(PanelPresenter.withTrigger(text, ""), trigger: MagicChord.name(chord, language: language, terms: terms))
    }

    public static func triggered(_ text: String, trigger: String) -> String {
        let named = trigger == "@" ? text : text.replacingOccurrences(of: "@", with: trigger)
        return named.contains(verbatimAt) ? named.replacingOccurrences(of: verbatimAt, with: "@") : named
    }

    public static func verbatim(_ argument: String) -> String { argument.replacingOccurrences(of: "@", with: verbatimAt) }

    static let verbatimAt = String(decoding: [0xFDD0 as UInt16], as: UTF16.self)

    private static let clock24State = Locked<Bool?>(initialState: nil)
    private static let commandTriggerState = Locked(initialState: "@")
    private static let agentNameState = Locked(initialState: AgentKind.claude.displayName())
    static let noteDestinationState = Locked<String?>(initialState: nil)

    public static func afterChineseWord(_ name: String) -> String {
        guard let first = name.unicodeScalars.first else { return name }
        let joined =
            first.properties.isIdeographic || [0x201C, 0x2018].contains(first.value)
            || (0x2E80...0x303F).contains(first.value) || (0x3040...0x30FF).contains(first.value)
            || (0xAC00...0xD7AF).contains(first.value) || (0xFF00...0xFFEF).contains(first.value)
        return joined ? name : " " + name
    }

    public static func withPage(_ title: String) -> String {
        let short = title.count > 40 ? String(title.prefix(40)) + "…" : title
        guard !short.isEmpty else { return tr(" · 带上了网页", " · with the page") }
        return tr(" · 带上了网页「\(short)」", " · with the page “\(short)”")
    }

    public static func agentName(_ config: Config) -> String { config.agent.displayName(custom: config.agentCommand) }

    public static func answerLabel(_ command: Command?) -> String { words.answerLabel(command) }

    public static func ago(_ date: Date, now: Date = Platform.current.clock.now) -> String { words.ago(date, now: now) }
}

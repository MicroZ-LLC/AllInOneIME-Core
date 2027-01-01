import Foundation

extension UIText {
    public static func actionKeyNote(
        _ key: ActionKey, terms: PlatformTerms = Platform.current.terms,
        chord: KeyShortcut? = UIText.magicChord
    ) -> String {
        triggered(
            terms.keyStyle == .names ? windowsActionKeyNote(key, terms: terms) : macActionKeyNote(key), trigger: commandTrigger,
            chord: chord,
            terms: terms)
    }

    private static func macActionKeyNote(_ key: ActionKey) -> String {
        switch key {
        case .enter:
            return tr(
                "@ 命令写完按 ⏎ 执行。拼音没选完时，⏎ 把字母原样放进去，和平时打字一样。没有 @ 时 ⏎ 就是普通回车。",
                "Return runs a command typed with @; while pinyin isn't picked yet, it puts in the letters as typed. "
                    + "Without @, Return is a normal Return.")
        case .optionTap:
            return tr(
                "按一下 ⌥ 马上松开，左右都行。@ 命令按 ⏎ 也执行。",
                "Press either ⌥ and let go right away. @ commands also run on Return.")
        case .optionSpace:
            return tr(
                "拼音没选完也可以直接按 ⌥空格。⌥空格被 Alfred、Raycast 等占用时，改用「单按 ⌥」。@ 命令按 ⏎ 也执行。",
                "⌥Space also works before the pinyin is picked. If Alfred, Raycast or another app uses ⌥Space, "
                    + "choose Tap ⌥. @ commands also run on Return.")
        case .space:
            return tr(
                "空格先选词，没有要选的了再按一次空格执行；英文模式下连按两次空格。@ 命令按 ⏎ 也执行。",
                "Space picks words; once nothing is left to pick, Space again runs it. In English mode, press Space twice. "
                    + "@ commands also run on Return.")
        case let .shortcut(key):
            return tr(
                "@ 命令写完按 \(key.name) 执行；⏎ 也执行，没有 @ 时 ⏎ 是普通回车。",
                "\(key.name) runs a command typed with @; Return does too, and without @ Return is a normal Return.")
        }
    }

    private static func windowsActionKeyNote(_ key: ActionKey, terms: PlatformTerms) -> String {
        switch key {
        case .enter:
            return tr(
                "@ 命令写完按 Enter 执行。拼音没选完时，Enter 把字母原样放进去，和平时打字一样。没有 @ 时 Enter 就是普通的换行。",
                "Enter runs a command typed with @; while pinyin isn't picked yet, it puts in the letters as typed. "
                    + "Without @, Enter is a normal Enter.")
        case .optionTap:
            return tr(
                "按一下 Ctrl 马上松开，左右都行。@ 命令按 Enter 也执行。",
                "Press either Ctrl and let go right away. @ commands also run on Enter.")
        case .optionSpace:
            return tr(
                "拼音没选完也可以直接按 Ctrl+空格。@ 命令按 Enter 也执行。",
                "Ctrl+Space also works before the pinyin is picked. @ commands also run on Enter.")
        case .space:
            return tr(
                "空格先选词，没有要选的了再按一次空格执行；英文模式下连按两次空格。@ 命令按 Enter 也执行。",
                "Space picks words; once nothing is left to pick, Space again runs it. In English mode, press Space twice. "
                    + "@ commands also run on Enter.")
        case let .shortcut(key):
            let name = terms.name(key, space: tr("空格", "Space"))
            return tr(
                "@ 命令写完按 \(name) 执行；Enter 也执行，没有 @ 时 Enter 是普通的换行。",
                "\(name) runs a command typed with @; Enter does too, and without @ Enter is a normal Enter.")
        }
    }

    public static var settingsWindowStrings: [String: String] {
        [
            "window.title": tr("AllInOneIME 设置", "AllInOneIME Settings"),
            "action.setKey": tr("保存", "Save"),
            "action.removeKey": tr("移除…", "Remove…", key: "action.removeKey"),
            "action.test": tr("测试", "Test"),
            "action.browse": tr("打开插件库", "Open the Library"),
            "action.install": tr("安装", "Install"),
            "action.check": tr("检查更新", "Check for updates"),
            "action.update": tr("更新", "Update"),
            "action.remove": tr("移除", "Remove"),
            "action.save": tr("新建…", "New…"),
            "action.save.item": tr("编辑…", "Edit…"),
            "action.delete": tr("移除…", "Remove…"),
            "action.add": tr("添加", "Add"),
            "action.hide": tr("隐藏", "Hide"),
            "action.show": tr("显示", "Show"),
            "action.cancel": tr("取消", "Cancel"),
            "action.signIn": tr("登录", "Sign In"),
            "action.signOut": tr("退出", "Sign Out"),
            "action.refresh": tr("刷新", "Refresh"),
            "action.reload": tr("立即刷新", "Refresh Now"),
            "action.open": tr("打开", "Open"),
            "action.new": tr("新建", "New"),
            "action.ask": tr("发送", "Send"),
            "action.apply": tr("应用", "Apply"),
            "action.dismiss": tr("取消", "Cancel"),
            "action.undo": tr("撤销", "Undo"),
            "action.done": tr("完成", "Done"),
            "action.report.send": tr("发送", "Send"),
            "action.report.post": tr("在 GitHub 上公开提交…", "Post It Publicly on GitHub…"),
            "action.report.copy": tr("复制报告", "Copy the Report"),
            "action.probe": tr("刷新", "Refresh"),
            "action.check.run": tr("检查", "Check"),
            "action.fix.enableInputMethod": tr("重新启用输入法", "Enable Input Method"),
            "action.fix.openPrivacy": tr("打开系统设置", "Open System Settings"),
            "action.fix.downloadPack": tr("下载", "Download"),
            "action.fix.repairConfig": tr("查看修改…", "Review Changes…"),
            "action.fix.signIn": tr("登录…", "Sign In…"),
            "action.fix.openKeyField": tr("添加密钥…", "Add Key…"),
            "action.fix.turnOnAutocomplete": tr("打开", "Turn On"),
            "action.fix.copyCommand": tr("复制命令", "Copy Command"),
            "action.fix.checkForUpdates": tr("检查更新", "Check for Updates"),
            "action.source.check": tr("立即检查", "Check Now"),
            "action.source.update": tr("更新", "Update"),
            "action.source.review": tr("检查并启用…", "Review…", key: "extensionSource.reviewAndEnable"),
            "action.source.enable": tr("启用", "Enable"),
            "action.source.reclone": tr("重新克隆…", "Re-clone…"),
            "action.source.pin": tr("固定在当前提交", "Pin to This Commit"),
            "action.source.reveal": tr("打开文件夹", "Open Folder"),
            "action.source.choose": tr("选这个", "Use This One"),
            "action.openInTerminal": tr("在终端窗口打开", "Open in a terminal"),
            "action.retry": tr("重试", "Retry"),
            "action.removePack": tr("移除…", "Remove…", key: "action.removeKey"),
            "action.subscribe": tr("订阅：$3/月 3000 次", "Subscribe: $3/month for 3000"),
            "action.manageSubscription": tr("管理订阅", "Manage Subscription"),
            "confirm.removeKey": tr("移除「{name}」？", "Remove “{name}”?"),
            "confirm.delete": tr("移除「{name}」？", "Remove “{name}”?"),
            "confirm.removeItem": tr("移除「{name}」？", "Remove “{name}”?", key: "confirm.removeItem"),
            "confirm.removePack": tr(
                "移除「{name}」？也会从输入语言里移除；以后加回来时要重新下载。",
                "Remove “{name}”? Its language is removed from your input languages too; adding it back downloads it again."),
            "save": tr("保存", "Save"),
            "cancel": tr("取消", "Cancel"),
            "choose": tr("选择…", "Choose…"),
            "moveUp": tr("上移", "Move up"),
            "moveDown": tr("下移", "Move down"),
            "remove": tr("移除", "Remove"),
            "add": tr("添加…", "Add…"),
            "paste": tr("粘贴", "Paste it"),
            "working": tr("正在进行…", "Working…"),
        ]
    }

    public static func describe(_ problem: CustomCommand.Problem) -> String {
        switch problem {
        case .emptyName: return tr("给命令起个名字", "Give the command a name")
        case .nameNotLetters: return tr("名字只能用英文字母（最多 24 个）", "Names are letters only (24 at most)")
        case .nameTaken: return tr("这个名字已经有命令在用了", "Another command has this name")
        case .emptyPrompt: return tr("写上给 AI 的指令", "Write the instruction for the AI")
        case .emptyCommand: return tr("写上要运行的命令", "Write the command to run")
        case .unbalancedQuote: return tr("命令里有引号没有配对", "A quote in the command isn't closed")
        case .link(.empty): return tr("写上要打开的网址", "Write the address to open")
        case .link(.notHTTPS): return tr("网址要以 https:// 开头", "The address must start with https://")
        case .link(.placeholderCount): return tr("网址里要有一个 {input}", "Put {input} in the address once")
        case .link(.placeholderNotInQuery): return tr("{input} 要放在 ? 后面", "Put {input} after the ? in the address")
        case .link(.invalid): return tr("网址格式不对", "The address isn't valid")
        case .emptyText: return tr("写上要插入的文字", "Write the text to insert")
        case .twoCursors: return tr("{cursor} 只能有一个", "{cursor} can appear only once")
        case .badPrefix:
            return tr(
                "前缀要写 1 到 16 个英文字母、数字或 . _ - #，不能以 @ 开头，比如 JIRA-",
                "The prefix must be 1 to 16 letters, digits or . _ - #, not starting with @, like JIRA-")
        case let .prefixIsMagicKey(trigger):
            return tr(
                "前缀不能以魔法键 \(trigger) 开头：打 \(trigger) 会打开命令列表",
                "The prefix can't start with the magic key \(trigger): typing it opens the command list")
        case .badTemplate:
            return tr("插入模板写得不对：每个 { 都要有 }，比如 {arg} {title}", "An insert template isn't valid: close each { with }, like {arg} {title}")
        case .timeoutTooLong: return tr("建议来源最多运行 20 秒", "A suggestion source can run 20 seconds at most")
        case let .suggestions(reason): return tr("不能作为建议来源：", "Can't be a suggestion source: ") + reason
        }
    }

    public static func suggestionsProgramRuns(on device: PlatformTerms.Device) -> String {
        device == .mac
            ? tr(
                "这个程序会在你的 Mac 上运行：有输入框获得焦点时拿列表（可能是密码框，但输入框里的内容一概不给它），之后按刷新间隔再拿；边打边查时把前缀后面打的字作为一个参数给它，密码框里从不查。只加你自己写的、信得过的程序。",
                "The program runs on your Mac: for its list when a text field gets the focus (it may be a password field: nothing of the field is given to it), then at the refresh interval; with Look up as you type, with what you type after the prefix as one argument, never in a password field. Add only programs you wrote and trust."
            )
            : tr(
                "这个程序会在这台电脑上运行：有输入框获得焦点时拿列表（可能是密码框，但输入框里的内容一概不给它），之后按刷新间隔再拿；边打边查时把前缀后面打的字作为一个参数给它，密码框里从不查。只加你自己写的、信得过的程序。",
                "The program runs on this PC: for its list when a text field gets the focus (it may be a password field: nothing of the field is given to it), then at the refresh interval; with Look up as you type, with what you type after the prefix as one argument, never in a password field. Add only programs you wrote and trust."
            )
    }

    public static func showInCommandList(
        trigger: String = UIText.commandTrigger, chord: KeyShortcut? = UIText.magicChord,
        terms: PlatformTerms = Platform.current.terms
    ) -> String {
        triggered(tr("在 @ 列表里显示", "Show in the @ list"), trigger: trigger, chord: chord, terms: terms)
    }

    public static func showInCommandListHelp(
        trigger: String = UIText.commandTrigger, chord: KeyShortcut? = UIText.magicChord,
        terms: PlatformTerms = Platform.current.terms
    ) -> String {
        triggered(
            tr(
                "关掉后，它不在 @ 命令列表里，打 @ 加它的名字也只是普通文字；它的建议照常出现。",
                "Off: it isn't in the @ command list, and @ with its name is just text; its suggestions still show."), trigger: trigger,
            chord: chord, terms: terms)
    }

    public static func clipboardHistoryHelp(terms: PlatformTerms = Platform.current.terms) -> String {
        if terms.device == .pc { return clipboardHistoryHelpOnPC }
        return tr(
            "按 \(terms.paste) 列出最近复制的文字和图片，选一条放进去；不记密码管理器隐藏的内容。",
            "\(terms.paste) lists the text and images you copied lately to put one back in; never what a password manager hides.")
    }

    private static var clipboardHistoryHelpOnPC: String {
        tr(
            "按 Ctrl+V 列出最近复制的文字和图片，选一条放进去；连按两次 Ctrl+V 就是平常的粘贴。只存在这台电脑上，不记密码管理器隐藏的内容；关掉就清空。",
            "Ctrl+V lists the text and images you copied lately to put one back in; press it twice to paste as usual. Kept on this PC only, never what a password manager hides; turning it off deletes it."
        )
    }

    public static var clipboardHistoryLimitLabel: String { tr("保留最近几条", "Keep the last") }

    public static func keyHintsHelp(terms: PlatformTerms = Platform.current.terms) -> String {
        tr(
            "候选框底部的按键说明（\(terms.enter) 上屏、Esc 取消……）。熟悉以后可以关掉，候选框更小。",
            "The keys explained at the bottom of the candidate box (\(terms.enter) inserts, Esc cancels…). Turn them off once you know them for a smaller box."
        )
    }

    public static var translateAsYouTypeLabel: String { tr("边打边译（长按 Shift 2 秒）", "Translate as You Type (hold Shift 2 seconds)") }

    public static func translateAsYouTypeHelp(terms: PlatformTerms = Platform.current.terms) -> String {
        tr(
            "单独按住 Shift 2 秒开始，再按住 2 秒停止。打的字按 \(terms.enter) 就译好上屏，按 \(terms.shiftEnter) 上屏原文。翻译成哪些语言，在「AI 命令」的「翻译成」里选。关掉后，按住 Shift 什么都不做。",
            "Hold Shift on its own for 2 seconds to start, and again to stop. \(terms.enter) puts in what you typed, translated; \(terms.shiftEnter) puts it in as typed. Pick the languages in AI commands → Translate to. When this is off, holding Shift does nothing."
        )
    }

    public static var voiceInputLabel: String { tr("按住 fn 说话，松开结束", "Hold fn to talk, release to stop") }
    public static var voiceInputHelp: String {
        [
            tr("或者一起按 fn 和 ⌃ 再松开，不用按住；再按一次结束。", "Or press fn and ⌃ together and let go to talk hands-free; again to stop."),
            tr(
                "在这台 Mac 上识别，不上传。需要 macOS 收得到的 fn 键（有些外接键盘不把它发给 Mac）。",
                "Recognized on this Mac, never uploaded. Needs an fn key that macOS sees (some external keyboards don't send it)."),
            tr(
                "微信等 App 也在听 fn 时会一起录音：在那个 App 里关掉它的快捷键。",
                "If another app also listens for fn (WeChat does by default), both record: turn its shortcut off."),
        ].joined(separator: "\n")
    }

    public static var voiceInputLabelWindows: String { tr("按住右 Ctrl 说话，松开结束", "Hold right Ctrl to talk, release to stop") }
    public static var voiceInputHelpWindows: String {
        [
            tr(
                "或者一起按右 Ctrl 和 Alt 再松开，不用按住；再按一次结束。",
                "Or press right Ctrl and Alt together and let go to talk hands-free; again to stop."),
            tr(
                "在这台电脑上识别，不上传。有些笔记本键盘没有右边的 Ctrl。",
                "Recognized on this PC, never uploaded. Some laptop keyboards have no right Ctrl."),
        ].joined(separator: "\n")
    }

    public static var voiceLimitLabel: String { tr("不按键说话最长", "Hands-free talking stops after") }
    public static var voiceLimitHelp: String {
        tr(
            "旁边一直有人说话或开着电视也会到时结束；听到的内容照常上屏。",
            "Even if others keep talking or a TV is on. What was heard goes in.")
    }
    public static func voiceLimitChoice(_ minutes: Int) -> String {
        minutes == 1 ? tr("1 分钟", "1 minute") : tr("\(minutes) 分钟", "\(minutes) minutes")
    }

    public static var chineseCharactersLabel: String { tr("字形", "Characters") }
    public static var chineseCharactersHelp: String {
        tr(
            "拼音和 AI 的回复用简体字还是繁体字；台湾的还会换成台湾的用词（软件 → 軟體）。",
            "Simplified or Traditional characters, for pinyin and the AI's replies; Taiwan's also uses Taiwan's words (软件 → 軟體).")
    }

    public static var switchKeyLabel: String { tr("切换输入语言", "Switch input language") }
    public static func name(_ key: SwitchKey) -> String {
        switch key {
        case .shift: return tr("单按 Shift", "Tap Shift")
        case .capsLock: return tr("按大写锁定键", "Caps Lock")
        }
    }
    public static func switchKeyHelp(_ key: SwitchKey) -> String? {
        key == .capsLock ? tr("大写锁定键不再锁大写，打大写用 Shift。", "Caps Lock no longer locks capitals; type them with Shift.") : nil
    }

    public static func inputLanguagesHelp(_ config: Config) -> String {
        let help = inputLanguagesHelp(config.switchKey, switches: config.inputs.count > 1)
        let isFull = config.inputLanguages.count >= Config.maxInputLanguages && config.codingLanguage != nil
        return config.readsKanjiAsJapanese || isFull ? help + "\n" + japaneseInputNote : help
    }

    public static var japaneseInputNote: String {
        triggered(
            tr(
                "还不能打日语。先用 macOS 自带的输入法打，再选中文字用 @improve 或 @translate。",
                "Japanese can't be typed yet. Type it with macOS's own input, then select it and use @improve or @translate."
            ))
    }

    public static func inputLanguagesHelp(_ key: SwitchKey, switches: Bool) -> String {
        switch (key, switches) {
        case (.shift, true): return tr("单按 Shift 切换；新的输入框从第一个开始。", "Tap Shift to switch; new text fields start in the first.")
        case (.shift, false): return tr("只有一种时 Shift 不切换", "With one, Shift doesn't switch")
        case (.capsLock, true):
            return tr("按大写锁定键切换；新的输入框从第一个开始。", "Press Caps Lock to switch; new text fields start in the first.")
        case (.capsLock, false): return tr("只有一种时大写锁定键不切换", "With one, Caps Lock doesn't switch")
        }
    }

    public static var pinyinSchemeLabel: String { tr("输入方式", "Typing") }
    public static var pinyinSchemeHelp: String {
        tr(
            "全拼（nihao）· 双拼（小鹤：nihc）· 注音，大千键位（ㄋㄧˇ：su3）· 五笔 86（王：gggg）· 速成（你：of）",
            "Full pinyin (nihao) · Shuangpin (Xiaohe: nihc) · Zhuyin, Daqian keys (ㄋㄧˇ: su3) · Wubi 86 (王: gggg) · Quick (你: of)")
    }

    public static var shapeCodeLabel: String { tr("辅助码", "Shape codes") }
    public static var shapeCodeHelp: String {
        tr(
            "拼音后按 ` 或单击右 ⌥，再打形码，筛出想要的字",
            "After the pinyin, press ` or tap right ⌥, then type the shape code to narrow the candidates")
    }
    static var shapeCodeHelpWithoutTap: String {
        tr("拼音后按 `，再打形码，筛出想要的字", "After the pinyin, press `, then type the shape code to narrow the candidates")
    }
    public static var shapeCodeOff: String { tr("关闭", "Off", key: "shapeCode.off") }

    public static func describe(_ refused: CustomCommand.Refused) -> String {
        let reason: String
        switch refused.reason {
        case let .wrongKind(field, kind):
            let kind =
                switch kind {
                case .text: tr("文字", "text")
                case .number: tr("数字", "a number")
                case .wholeNumber: tr("整数", "a whole number")
                case .trueOrFalse: tr("true 或 false", "true or false")
                case .list: tr("列表 [ … ]", "a list, [ … ]")
                }
            reason = tr("「\(field)」应该是\(kind)", "“\(field)” should be \(kind)")
        case let .missing(field): reason = tr("缺少「\(field)」", "“\(field)” is missing")
        case .unreadable: reason = tr("读不出一个命令", "it can't be read as a command")
        }
        return tr("这个命令没有用上：\(reason)", "This command isn't used: \(reason)")
    }
}

extension TypeOut {
    public static func label(rate: Double) -> String {
        if rate >= 1 { return tr("每秒 \(Int(clamping: rate)) 个字", "\(Int(clamping: rate)) a second") }
        let seconds = 1 / rate
        let shown = seconds < 2 ? String(format: "%.1f", seconds) : String(Int(clamping: seconds))
        return tr("\(shown) 秒一个字", "\(shown) s each")
    }

    public static func rounded(rate: Double) -> Double {
        if rate >= 1 { return rate.rounded() }
        let seconds = 1 / rate
        return 1 / (seconds < 2 ? (seconds * 10).rounded() / 10 : seconds.rounded())
    }
}

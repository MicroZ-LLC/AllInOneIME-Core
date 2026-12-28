import Foundation

public enum SessionText {
    private static let oneLine = 48

    public static func selectionPreview(_ text: String, limit: Int = 60, room: Int = .max) -> String {
        let line = text.split(omittingEmptySubsequences: true, whereSeparator: \.isNewline).joined(separator: " ↵ ")
            .trimmingCharacters(in: .whitespaces)
        var taken = 0
        let shown = line.prefix(limit).prefix {
            taken += $0.columns; return taken <= room
        }
        return shown.endIndex < line.endIndex ? String(shown) + "…" : line
    }

    public static func preview(_ text: String, limit: Int = 280) -> String {
        text.count > limit ? String(text.prefix(limit)) + "…" : text
    }

    public static func openRow(
        _ result: SearchResult, language: String,
        terms: PlatformTerms = Platform.current.terms
    ) -> (text: String, comment: String) {
        let t = InterfaceWords(language: language)
        func shown(_ text: String) -> String { CandidateParser.stripControls(text, removing: true) }
        if result.webURL != nil { return (shown(result.name), t.tr("在浏览器中打开", "open in the browser", key: "openRow.inBrowser")) }
        let folder = abbreviatingHome((result.path as NSString).deletingLastPathComponent)
        var place =
            terms.isApp(result.path) || result.path == OneAt.windowsSettingsPath
            ? t.tr("应用", "app")
            : result.isFolder && !folder.hasSuffix("/") ? folder + "/" : folder
        if result.reveals { place += " · " + revealWord(t, terms: terms) }
        return (
            shown(InterfaceLanguage.isSimplifiedChinese(language) ? result.chineseName ?? result.name : result.name),
            shown(result.matchedContent ? t.tr("内容", "content") + " · " + place : place)
        )
    }

    public static func openAction(_ result: SearchResult, _ t: InterfaceWords, terms: PlatformTerms) -> String {
        result.reveals ? revealWord(t, terms: terms) : t.tr("打开", "open")
    }

    static func revealWord(_ t: InterfaceWords, terms: PlatformTerms) -> String {
        terms.device == .mac ? t.tr("在访达中显示", "Show in Finder") : t.tr("在文件资源管理器中显示", "Show in File Explorer")
    }

    static func abbreviatingHome(_ path: String) -> String {
        #if canImport(Darwin)
        return (path as NSString).abbreviatingWithTildeInPath
        #else
        let home = CorePaths.home.path
        guard !home.isEmpty, home != "/" else { return path }
        if path == home { return "~" }
        return path.hasPrefix(home + "/") ? "~" + path.dropFirst(home.count) : path
        #endif
    }

    public static func selectionUnchanged(_ now: Range<Int>?, reported: Range<Int>?, in current: FieldInfo) -> Bool {
        guard now != reported else { return true }
        guard current.tellsNoField, let reported, !reported.isEmpty else { return false }
        return now == reported.upperBound..<reported.upperBound
    }

    public static func afterSelection(_ text: String, _ selection: Composer.Selection) -> (text: String, at: Int)? {
        guard let range = selection.range, !selection.text.isEmpty, text.hasPrefix(selection.text),
            text.utf16.starts(with: selection.text.utf16)
        else { return nil }
        let rest = (text as NSString).substring(from: (selection.text as NSString).length)
        guard !rest.isEmpty else { return nil }
        return (rest, range.upperBound)
    }

    public static func selectionNotReplaced(
        _ selection: Composer.Selection, by result: String,
        read: (Range<Int>) -> String?
    ) -> Bool? {
        guard let range = selection.range, range.lowerBound >= 0, !selection.text.isEmpty,
            !(result.hasPrefix(selection.text) && result.utf16.starts(with: selection.text.utf16))
        else { return nil }
        let start = range.lowerBound
        func readFromStart(_ count: Int) -> String? { count <= Int.max - start ? read(start..<start + count) : nil }
        guard let there = readFromStart(selection.text.utf16.count) else { return nil }
        guard there == selection.text else { return false }
        guard let resultThere = readFromStart(result.utf16.count) else { return nil }
        return resultThere != result
    }

    public static func noticeDuration(_ text: String, long: Bool) -> TimeInterval {
        long ? 12 : min(5, 1.2 + Double(text.count) * 0.06)
    }

    public static func hasTranslationTarget(for input: String, config: Config) -> Bool {
        let own = config.writtenLanguage(of: input)
        return config.outputLanguages.contains { !$0.isSame(as: own) }
    }

    public static func noTranslationTarget(_ terms: PlatformTerms) -> String {
        let (enter, page) = (terms.enter, terms.device == .mac ? tr("AI 命令", "AI commands") : tr("翻译与改写", "Translate & Rewrite"))
        return tr(
            "还没有要翻译成的语言：按 \(enter) 打开设置 →「\(page)」加一种", "No language to translate into yet: \(enter) opens Settings → \(page) to add one")
    }

    public static func draftHint(
        _ composer: Composer, config: Config, language: String,
        terms: PlatformTerms = Platform.current.terms
    ) -> String {
        guard let command = composer.draftCommand else { return "" }
        let t = InterfaceWords(language: language)
        let key = composer.actionKey, paste = terms.paste
        let how =
            key != .space
            ? t.name(key, terms: terms)
            : composer.spaceActs ? t.name(ActionKey.space, terms: terms) : t.tr("连按两次空格", "Space twice")
        if let preview = composer.snippetPreview { return "\(how) → “" + selectionPreview(preview, limit: 80) + "”" }
        if let selected = composer.selectionInUse {
            if command.kind == .convert, !composer.sentWords.isEmpty {
                return "\(how) → " + t.tr("按你写的要求改选中的文字", "rewrite the selection as you asked")
            }
            let text = composer.sentWords.isEmpty ? selected : composer.sentWords
            return "\(how) → "
                + t.action(
                    command, input: config.language(of: text), config: config, draft: composer.draft, terms: terms,
                    text: text, commands: composer.commands)
        }
        if command == .reply, composer.sentText.isEmpty, composer.attachment == nil {
            return t.tr("回复对方：\(paste) 粘贴消息或截图", "Reply: paste their message or a screenshot with \(paste)")
        }
        if composer.readingScreenshot { return composer.messages.reply.reading }
        if composer.sentWords.isEmpty, composer.attachment == nil {
            return t.tr("写点内容，或按 \(paste) 粘贴", "Write something, or \(paste) to paste")
        }
        let words = composer.sentWords, japanese = config.writtenLanguage(of: words) == .japanese ? words : nil
        return "\(how) → "
            + t.action(
                command, input: config.language(of: words), config: config, draft: composer.draft,
                terms: terms, text: japanese, commands: composer.commands)
    }

    static func refinement(_ asked: String, limit: Int, _ words: InterfaceWords) -> String {
        asked == Composer.moreReplies ? words.tr("再写三条", "three more") : preview(asked, limit: limit)
    }

    static func refining(_ asked: String, _ words: InterfaceWords) -> String {
        let step = refinement(asked, limit: 40, words)
        return words.tr("按「\(step)」修改中…", "Refining: \(step)…")
    }

    public static func refineHeader(_ composer: Composer, language: String) -> String? {
        let history = composer.refineHistory
        guard composer.isLevelTwo, !history.isEmpty, !composer.isQuestionChat else { return nil }
        let words = InterfaceWords(language: language)
        var steps: [(asked: String, times: Int)] = []
        for asked in history {
            if steps.last?.asked == asked { steps[steps.count - 1].times += 1 } else { steps.append((asked, 1)) }
        }
        let said = steps.map { refinement($0.asked, limit: 30, words) + ($0.times > 1 ? " ×\($0.times)" : "") }.joined(separator: " · ")
        return words.tr("已修改：", "Refined: ") + said
    }

    public static func attachmentHeader(
        _ composer: Composer, language: String,
        terms: PlatformTerms = Platform.current.terms
    ) -> [String] {
        let t = InterfaceWords(language: language)
        switch composer.attachment {
        case .screenshot(.recognizing)?:
            return [composer.messages.reply.reading]
        case let .screenshot(.ready(text))? where composer.sendsScreenshotImage:
            return [screenshotSent(text, language: language)]
        case let .screenshot(.ready(text))?:
            let lines = text.lineCount
            switch terms.device {
            case .mac:
                return [
                    lines == 1
                        ? t.tr("截图 · 1 行（本机识别）", "Screenshot · 1 line (read on this Mac)")
                        : t.tr("截图 · \(lines) 行（本机识别）", "Screenshot · \(lines) lines (read on this Mac)"),
                    t.tr("图片不会离开这台 Mac，只发送认出的文字", "The image stays on this Mac; only its text is sent"),
                ]
            case .pc:
                return [
                    lines == 1
                        ? t.tr("截图 · 1 行（本机识别）", "Screenshot · 1 line (read on this PC)")
                        : t.tr("截图 · \(lines) 行（本机识别）", "Screenshot · \(lines) lines (read on this PC)"),
                    t.tr("图片不会离开这台电脑，只发送认出的文字", "The image stays on this PC; only its text is sent"),
                ]
            }
        case let .copiedText(message)?:
            let count = message.count
            return [t.tr("复制的消息 · \(count) 字", "Copied message · \(count) characters")]
        case .front(.reading)?:
            return [FrontContext.reading(t)]
        case let .front(.ready(front))?:
            return [front.chip(t, limit: FrontContext.limit(composer.provider))] + (front.contentsNote(t).map { [$0] } ?? [])
        case nil:
            return []
        }
    }

    public static func selectionHeader(_ composer: Composer, language: String) -> String? {
        guard let selection = composer.selection?.text, !composer.showsReopenedResult else { return nil }
        let t = InterfaceWords(language: language)
        let count = selection.count
        if composer.selectionTooLong {
            return t.tr(
                "选中的文字太长（\(count) 字，最多 \(Composer.maxSelectionLength) 字），命令不用它",
                "The selection is too long (\(count) characters, \(Composer.maxSelectionLength) at most): not used")
        }
        if let command = composer.draftCommand, !Composer.usesSelection(command) {
            let kept = t.tr("@\(command.name) 不用选中的文字，它保持原样", "@\(command.name) doesn't use the selection; it stays as it is")
            return UIText.triggered(kept, trigger: composer.commandTrigger, chord: composer.magicChord)
        }
        let preview = selectionPreview(selection, room: oneLine)
        return count == 1
            ? t.tr("对选中的文字：“\(preview)”（1 字）", "On the selection: “\(preview)” (1 character)")
            : t.tr("对选中的文字：“\(preview)”（\(count) 字）", "On the selection: “\(preview)” (\(count) characters)")
    }

    public static func panelInput(_ composer: Composer) -> PanelModel.Input? {
        let text = composer.markedText
        guard !text.isEmpty || composer.showsOnlyTheCaret else { return nil }
        guard !composer.isLevelTwo, !composer.hidesPinyinCaret else { return PanelModel.Input(text: text, caret: nil) }
        return PanelModel.Input(text: text, caret: min(max(composer.markedCursor, 0), text.count))
    }

    public static func translateModeFooter(
        _ composer: Composer, language: String,
        terms: PlatformTerms = Platform.current.terms
    ) -> String? {
        guard composer.inModeComposition, let target = composer.translateMode?.target else { return nil }
        let t = InterfaceWords(language: language)
        let name = t.name(target), enter = terms.enter, shiftEnter = terms.shiftEnter
        return t.tr(
            "空格 选词 · \(enter) 翻译成\(name)上屏 · \(shiftEnter) 原文上屏",
            "Space picks · \(enter) translate to \(name) and insert · \(shiftEnter) as typed")
    }

    public static func name(
        _ destination: ChatHandoff.Destination, picked: AgentKind = .claude, custom: [String] = [],
        session: SessionAgent = .claude, language: String
    ) -> String {
        let t = InterfaceWords(language: language)
        switch destination {
        case .atAgent, .claudeCode, .geminiCLI, .kiroCLI, .customAgent:
            return shortName(destination, picked: picked, custom: custom, session: session, language: language)
        case .claudeSession:
            let name = session.displayName
            return t.tr("在 \(name) 里接着聊（同一个会话）", "Continue in \(name) (the same session)")
        case .claudeWeb: return t.tr("Claude 网页版", "Claude (web)")
        case .chatgpt: return t.tr("ChatGPT 网页版", "ChatGPT (web)")
        case .gemini: return t.tr("Gemini 网页版", "Gemini (web)")
        case .copy: return t.tr("复制对话", "Copy the conversation")
        case .codexCLI, .claudeApp, .codexApp:
            return shortName(destination, picked: picked, custom: custom, session: session, language: language)
        }
    }

    public static func shortName(
        _ destination: ChatHandoff.Destination, picked: AgentKind = .claude, custom: [String] = [],
        session: SessionAgent = .claude, language: String
    ) -> String {
        let t = InterfaceWords(language: language)
        switch destination {
        case .atAgent:
            let name = picked.displayName(custom: custom)
            guard UIText.magicChord == nil else { return t.tr("agent 命令用的 agent（\(name)）", "The agent command's agent (\(name))") }
            return UIText.triggered(t.tr("@agent 的 agent（\(UIText.verbatim(name))）", "@agent's agent (\(UIText.verbatim(name)))"))
        case .claudeCode, .geminiCLI, .kiroCLI, .customAgent: return destination.agent?.displayName(custom: custom) ?? ""
        case .claudeSession:
            let name = session.displayName
            return t.tr("\(name)（接着这个会话）", "\(name) (this session)")
        case .claudeWeb: return "Claude"
        case .chatgpt: return "ChatGPT"
        case .gemini: return "Gemini"
        case .copy: return t.tr("复制", "Copy")
        case .codexCLI: return SessionAgent.codex.displayName
        case .claudeApp: return t.tr("Claude Code（Claude 桌面版）", "Claude Code (Claude app)")
        case .codexApp: return t.tr("Codex 桌面版", "Codex app")
        }
    }

    public static func inputName(_ input: Language, language: String, chinese: ChineseCharacters = .simplified) -> String {
        let t = InterfaceWords(language: language)
        guard input == .chinese else { return t.name(input) }
        return chinese.isTraditional ? t.tr("中文（繁體）", "Chinese (Traditional)") : t.tr("中文", "Chinese", key: "inputLanguage.chinese")
    }

    public static func inputName(_ input: Input, language: String, coding: String?, chinese: ChineseCharacters = .simplified) -> String {
        guard input == .code else { return input.language.map { inputName($0, language: language, chinese: chinese) } ?? "" }
        let t = InterfaceWords(language: language)
        return coding.map { t.tr("代码（\($0)）", "Code (\($0))") } ?? t.tr("代码", "Code")
    }

    public static func toggled(_ name: String, in current: [String]) -> [String] {
        let enabled = RewriteStyle.resolve(current).map(\.name)
        if enabled.contains(name) { return enabled.filter { $0 != name } }
        return enabled + [name]
    }

    public static func toggled(_ language: Language, in languages: [Language]) -> [Language] {
        if languages.contains(language) { return languages == [language] ? languages : languages.filter { $0 != language } }
        return languages + [language]
    }
}

extension SessionText {
    static func screenshotSent(_ text: ScreenText, language: String) -> String {
        let t = InterfaceWords(language: language)
        let lines = text.lineCount
        guard lines != 1 else { return t.tr("截图 · 1 行 · 图片和认出的文字一起发给 AI", "Screenshot · 1 line · its image and text go to the AI") }
        return lines == 0
            ? t.tr("截图（没有文字）· 图片发给 AI", "Screenshot (no text) · its image goes to the AI")
            : t.tr("截图 · \(lines) 行 · 图片和认出的文字一起发给 AI", "Screenshot · \(lines) lines · its image and text go to the AI")
    }

    public static func followUpHeader(_ composer: Composer, language: String) -> [String] {
        let t = InterfaceWords(language: language)
        switch composer.followUpAttachment {
        case .screenshot(.recognizing)?: return [composer.messages.reply.reading]
        case let .screenshot(.ready(text))? where composer.sendsFollowUpImage: return [screenshotSent(text, language: language)]
        case let .screenshot(.ready(text))?:
            let lines = text.lineCount
            return [
                lines == 1
                    ? t.tr("截图 · 1 行 · 只发送认出的文字", "Screenshot · 1 line · only its text is sent")
                    : t.tr("截图 · \(lines) 行 · 只发送认出的文字", "Screenshot · \(lines) lines · only its text is sent")
            ]
        case .copiedText?, .front?, nil: return []
        }
    }
}

import Foundation

public struct PanelPresenter {
    public static func withTrigger(_ text: String, _ trigger: String) -> String {
        guard trigger != "@", let commandAt else { return text }
        return commandAt.stringByReplacingMatches(
            in: text, range: NSRange(text.startIndex..., in: text), withTemplate: NSRegularExpression.escapedTemplate(for: trigger))
    }

    private static let commandAt = try? NSRegularExpression(pattern: #"(?<![A-Za-z0-9_.])(?<!://\S{0,300})@(?=[A-Za-z])"#)

    public var config: Config
    public var language: String
    public var terms: PlatformTerms
    public var app: String?
    public var notice: String?
    public var elapsed: TimeInterval?
    public var fromCache: Bool
    public var hidden: Int
    public var shortened: Bool
    public var note: String?
    public var answer: Answer?

    public struct Answer: Equatable, Sendable {
        public var by: QuestionBackend
        public var newConversation: Bool
        public var tokens: Int?

        public init(by: QuestionBackend, newConversation: Bool = false, tokens: Int? = nil) {
            self.by = by
            self.newConversation = newConversation
            self.tokens = tokens
        }
    }
    public var agent: AgentKind
    public var agentCommand: [String]
    public var jargon: () -> [JargonEntry]
    public var scriptStatus: (ScriptCommand) -> String?
    public var chip: () -> TranslateMode.Chip?
    public var weekStats: () -> WeekStats.Snapshot?

    public init(
        config: Config, language: String, terms: PlatformTerms = Platform.current.terms, app: String? = nil,
        notice: String? = nil, elapsed: TimeInterval? = nil, fromCache: Bool = false, hidden: Int = 0,
        shortened: Bool = false, note: String? = nil, answer: Answer? = nil, agent: AgentKind = .claude,
        agentCommand: [String] = [],
        jargon: @escaping () -> [JargonEntry] = { [] }, scriptStatus: @escaping (ScriptCommand) -> String? = { _ in nil },
        chip: @escaping () -> TranslateMode.Chip? = { nil }, weekStats: @escaping () -> WeekStats.Snapshot? = { nil }
    ) {
        self.config = config
        self.language = language
        self.terms = terms
        self.app = app
        self.notice = notice
        self.elapsed = elapsed
        self.fromCache = fromCache
        self.hidden = hidden
        self.shortened = shortened
        self.note = note
        self.answer = answer
        self.agent = agent
        self.agentCommand = agentCommand
        self.jargon = jargon
        self.scriptStatus = scriptStatus
        self.chip = chip
        self.weekStats = weekStats
    }

    public static let earlierLimit = 160
    public static let latestLimit = 4000

    var t: InterfaceWords { InterfaceWords(language: language) }

    private func name(_ key: ActionKey) -> String { t.name(key, terms: terms) }

    var modelName: String {
        let config = config.applying(app: app)
        if config.provider == .apple { return "Apple Intelligence" }
        return SuggestedModel.suggested(for: config.provider).first { $0.id == config.modelId }?.title ?? "AI"
    }

    var time: String? { fromCache ? t.tr("缓存", "cached") : elapsed.map { String(format: "%.1fs", $0) } }

    func answerDetail(_ answer: Answer) -> String {
        guard answer.by.agent != nil else { return "" }
        var parts: [String] = []
        if answer.newConversation { parts.append(t.tr("新对话", "new conversation")) }
        if let tokens = answer.tokens, tokens > 0 {
            let count = Self.count(tokens)
            parts.append(t.tr("\(count) tokens", "\(count) tokens"))
        }
        return parts.joined(separator: " · ")
    }

    static func count(_ tokens: Int) -> String {
        if tokens < 1000 { return "\(tokens)" }
        if tokens < 10000 { return String(format: "%.1fk", (Double(tokens) / 100).rounded(.down) / 10) }
        return "\(tokens / 1000)k"
    }

    public func model(for composer: Composer) -> PanelModel {
        var presenter = self
        presenter.terms.roles = composer.modifierRoles
        return presenter.markingRewrites(
            config.keyHints ? presenter.panel(for: composer) : presenter.panel(for: composer).withoutKeyHints, composer)
    }

    private func panel(for composer: Composer) -> PanelModel {
        typealias Row = PanelModel.Row
        var model = PanelModel()
        let config = config
        let copy = terms.copy, paste = terms.paste, enter = terms.enter, shiftEnter = terms.shiftEnter, backspace = terms.backspace
        let insert = PanelModel.Hint(enter, t.tr("上屏", "insert")), copyHint = PanelModel.Hint(copy, t.tr("复制", "copy"))
        if composer.isQuestionChat { return chatModel(for: composer) }
        var pagedFrom: Int?
        if composer.isLevelTwo {
            let choices = composer.choices
            model.rows = choices.map { choice in
                switch choice.kind {
                case .original:
                    return Row(
                        label: choice.label, text: SessionText.preview(choice.text), comment: t.tr("原文", "original"),
                        kind: .original, action: t.tr("保留原文", "Keep original"))
                case .version:
                    return Row(
                        label: choice.label, text: SessionText.preview(choice.text), kind: .translation,
                        isComplete: choice.isComplete)
                case let .translation(code):
                    let language = t.name(OutputLanguage(code))
                    return Row(
                        label: choice.label, text: SessionText.preview(choice.text),
                        comment: language, kind: .translation,
                        isComplete: choice.isComplete, tag: Row.Tag(text: language))
                case let .rewrite(style):
                    let note =
                        style == RewriteStyle.jargonName
                        ? JargonLibrary.annotation(for: choice.text, entries: jargon(), chinese: t.chinese) : nil
                    let name = RewriteStyle.named(style).map(t.name) ?? style
                    return Row(
                        label: choice.label, text: SessionText.preview(choice.text),
                        comment: note.map { "\(name) · \($0)" } ?? name,
                        kind: .translation, isComplete: choice.isComplete,
                        tag: Row.Tag(text: name, tint: RewriteStyle.named(style)?.tag ?? ""))
                case .answer:
                    let text = choice.text.replacingOccurrences(of: "\n", with: " ↵ ")
                    return Row(
                        label: choice.label, text: SessionText.preview(text),
                        comment: choice.detail.map { SessionText.preview($0) } ?? t.answerLabel(composer.activeCommand),
                        kind: .translation, isComplete: choice.isComplete)
                case .shown:
                    return Row(
                        label: "", text: SessionText.preview(choice.text), comment: choice.detail.map { SessionText.preview($0) } ?? "",
                        kind: .candidate, pickable: false)
                case let .item(item):
                    return Row(
                        label: choice.label, text: SessionText.preview(choice.text),
                        comment: choice.detail.map { SessionText.preview($0) } ?? "", kind: .candidate, pickable: item.valid)
                case let .file(path) where path.hasPrefix(SearchResult.agentPrefix):
                    let task = composer.searchResults.first { $0.path == path }
                    let preview = (task?.note ?? task?.detail ?? "").replacingOccurrences(of: "\n", with: " ")
                    let state = AgentTaskMark.allCases.first { choice.text.hasPrefix($0.rawValue + " ") }
                    return Row(
                        label: choice.label, text: state.map { String(choice.text.dropFirst($0.rawValue.count + 1)) } ?? choice.text,
                        comment: preview.count > 60 ? String(preview.prefix(60)) + "…" : preview, kind: .candidate,
                        icon: state?.icon)
                case .send:
                    let to = composer.messageRecipient.map { $0.name.isEmpty ? $0.handle : "\($0.name)（\($0.handle)）" } ?? ""
                    return Row(
                        label: enter,
                        text: t.tr("发给 \(to)：", "Send to \(to): ")
                            + SessionText.preview(choice.text.replacingOccurrences(of: "\n", with: " ↵ ")),
                        kind: .translation, isComplete: choice.isComplete,
                        icon: composer.activeCommand.map(IconToken.command))
                case let .file(path):
                    let result = composer.searchResults.first { $0.path == path } ?? SearchResult(name: choice.text, path: path)
                    let row = SessionText.openRow(result, language: language, terms: terms)
                    return Row(label: choice.label, text: row.text, comment: row.comment, kind: .candidate, icon: IconToken.item(result))
                case let .reminder(reminder):
                    return Row(
                        label: choice.label, text: SessionText.preview(choice.text),
                        comment: t.when(reminder), kind: .candidate)
                case .issue, .sendReport, .copyReport:
                    return reportRow(choice, composer)
                }
            }
            for (index, choice) in choices.enumerated() where model.rows.indices.contains(index) {
                model.rows[index].pickable = Composer.picks(choice)
            }
            model.highlighted = composer.highlighted
            if composer.choicesArePaged { pagedFrom = composer.choicesFirstShown }
            let command = composer.activeCommand
            switch composer.phase {
            case _ where command?.kind == .report:
                reportPanel(&model, composer)
            case .translating:
                let polishing =
                    !composer.modeTranslating
                    && config.writtenLanguage(of: composer.selectionInUse ?? composer.sentText).isSame(as: config.outputLanguage)
                let loading =
                    command?.kind == .generate
                    ? t.tr("AI 回答中…", "Answering…")
                    : command?.script.map { t.tr("正在运行 \($0.title)…", "Running \($0.title)…") }
                        ?? (command?.kind == .run
                            ? t.tr("运行中…", "Running…")
                            : command?.kind == .link
                                ? t.tr("运行句中的命令，然后在浏览器打开…", "Running the commands inside, then opening the browser…")
                                : command == .open
                                    ? t.tr("搜索中…", "Searching…")
                                    : command == .tasks
                                        ? t.tr("读取后台任务…", "Reading the background tasks…")
                                        : command?.kind == .message
                                            ? t.tr("运行句中的命令…", "Running the commands in the message…")
                                            : polishing ? t.tr("AI 润色中…", "Polishing…") : t.tr("AI 翻译中…", "Translating…"))
                let refining = composer.refineHistory.last.map { SessionText.refining($0, t) }
                model.status = choices.count <= 1 ? .loading(composer.isRefining ? refining ?? loading : loading) : .none
                let writing = command == nil || command?.kind == .convert, answering = command?.kind == .generate && command?.script == nil
                model.numberedRowsComing = writing || answering
                if writing || answering, !composer.isRefining, choices.first?.kind == .original {
                    model.pending = max(0, (writing ? 3 : 1) - (choices.count - 1))
                    model.note = t.tr("\(modelName) 在写…", "\(modelName) is writing…")
                    model.hints = [PanelModel.Hint("Esc", t.tr("取消", "cancel"))]
                }
                model.footer =
                    composer.modeTranslating
                    ? modeTranslatingFooter
                    : command == .open
                        ? t.tr("搜索中… · Esc 返回", "Searching… · Esc back")
                        : command?.kind == .link
                            ? t.tr("完成后在浏览器打开 · Esc 返回", "Opens in the browser when done · Esc back")
                            : command?.script?.output == .show
                                ? t.tr(
                                    "运行中… · \(copy) 复制 · Esc 停止 · 离开输入框后在后台继续",
                                    "Running… · \(copy) copy · Esc stop · goes on in the background if you leave")
                                : command?.script != nil
                                    ? t.tr("运行中… · Esc 停止", "Running… · Esc stop")
                                    : composer.isRefining
                                        ? t.tr(
                                            "修改中… · 可以接着打下一步要求 · Esc 上一版",
                                            "Refining… · type the next step meanwhile · Esc previous")
                                        : loading + t.tr(" · 0 原文 · Esc 返回", " · 0 original · Esc back")
            case .choosing where command?.kind == .message:
                model.footer = t.tr("\(enter) 发送 · Esc 返回修改", "\(enter) send · Esc back to edit")
            case .choosing where composer.offersMoreReplies && composer.refineLine == nil && composer.refineError == nil:
                model.footer = t.tr(
                    "\(terms.again) 再写三条 · 打字后 \(shiftEnter) 修改 · 空格 / \(enter) 上屏 · 数字选择 · Esc 返回",
                    "\(terms.again) three more · Type, \(shiftEnter) refine · Space / \(enter) insert · digits pick · Esc back")
                model.hints = [
                    insert, PanelModel.Hint(terms.again, t.tr("再写三条", "three more")), PanelModel.Hint("Esc", t.tr("返回", "back")),
                ]
                model.detail = time
            case .choosing where command == .tasks:
                model.footer =
                    terms.terminal == .terminalApp
                    ? t.tr(
                        "\(enter) 在终端打开 · 数字选择 · \(copy) 复制回复 · Esc 返回",
                        "\(enter) open in Terminal · digits pick · \(copy) copy the reply · Esc back")
                    : t.tr(
                        "\(enter) 在终端打开 · 数字选择 · \(copy) 复制回复 · Esc 返回",
                        "\(enter) open in a terminal · digits pick · \(copy) copy the reply · Esc back")
                model.hints = [PanelModel.Hint(enter, t.tr("打开", "open")), PanelModel.Hint(copy, t.tr("复制回复", "copy the reply"))]
            case .choosing where command?.script != nil:
                let picks = composer.choices.contains { if case .item = $0.kind { return true } else { return false } }
                model.footer =
                    command?.script?.output == .show && !picks
                    ? t.tr("\(enter) 关闭 · \(copy) 复制全部 · Esc 返回", "\(enter) close · \(copy) copy all · Esc back")
                    : picks
                        ? t.tr("\(enter) 选中这一项 · 数字选择 · \(copy) 复制 · Esc 返回", "\(enter) pick · digits pick · \(copy) copy · Esc back")
                        : t.tr(
                            "空格 / \(enter) 上屏 · 数字选择 · \(copy) 复制 · Esc 返回",
                            "Space / \(enter) insert · digits pick · \(copy) copy · Esc back")
                model.hints =
                    command?.script?.output == .show && !picks
                    ? [PanelModel.Hint(enter, t.tr("关闭", "close")), PanelModel.Hint(copy, t.tr("复制全部", "copy all"))]
                    : [picks ? PanelModel.Hint(enter, t.tr("选中这一项", "pick")) : insert, copyHint]
                model.detail = elapsed.map { String(format: "%.1fs", $0) }
            case .choosing:
                model.footer =
                    command == .open
                    ? t.tr(
                        "空格 / \(enter) 打开 · 数字选择 · \(copy) 复制路径 · Esc 返回",
                        "Space / \(enter) open · digits pick · \(copy) copy path · Esc back")
                    : command == .reminder
                        ? t.tr(
                            "\(enter) / 空格 加到提醒事项 · Esc 返回修改 · \(copy) 复制",
                            "\(enter) / Space add to Reminders · Esc back to edit · \(copy) copy")
                        : composer.refineLine != nil
                            ? t.tr(
                                "\(shiftEnter) 修改 · \(enter) 上屏 · \(backspace) 删字 · Esc 清除 · ↑↓ 选择",
                                "\(shiftEnter) refine · \(enter) insert · \(backspace) delete · Esc clear · ↑↓ choose")
                            : composer.canRefine
                                ? (composer.refineHistory.isEmpty
                                    ? t.tr(
                                        "打字后 \(shiftEnter) 修改 · 空格 / \(enter) 上屏 · 数字选择 · 0 原文 · \(copy) 复制 · Esc 返回",
                                        "Type, \(shiftEnter) refine · Space / \(enter) insert · digits pick · 0 original · \(copy) copy · Esc back"
                                    )
                                    : t.tr(
                                        "打字后 \(shiftEnter) 再改 · 空格 / \(enter) 上屏 · 数字选择 · 0 原文 · Esc 上一版",
                                        "Type, \(shiftEnter) refine · Space / \(enter) insert · digits pick · 0 original · Esc previous"))
                                : t.tr(
                                    "空格 / \(enter) 上屏 · 数字选择 · 0 原文 · \(copy) 复制 · Esc 返回",
                                    "Space / \(enter) insert · digits pick · 0 original · \(copy) copy · Esc back")
                model.hints =
                    command == .open
                    ? [PanelModel.Hint(enter, t.tr("打开", "open")), PanelModel.Hint(copy, t.tr("复制路径", "copy path"))]
                    : command == .reminder
                        ? [PanelModel.Hint(enter, t.tr("加到提醒事项", "add to Reminders")), copyHint]
                        : composer.refineLine != nil
                            ? [PanelModel.Hint(shiftEnter, t.tr("修改", "refine")), insert]
                            : composer.canRefine && !composer.refineHistory.isEmpty
                                ? [insert, PanelModel.Hint("Esc", t.tr("上一版", "previous"))]
                                : [insert, copyHint]
                if let error = composer.refineError { model.status = .error(error) }
                if command != .open && command != .reminder {
                    model.detail = time
                }
            case let .failed(message):
                model.status = .error(message)
                model.highlighted = nil
                model.footer =
                    command == .reminder
                    ? t.tr("Esc 返回修改", "Esc back to edit")
                    : composer.failureFixedIn != nil
                        ? t.tr("空格 / \(enter) 打开设置 · 0 原文 · Esc 返回", "Space / \(enter) open the settings · 0 original · Esc back")
                        : composer.actionKey == .enter
                            ? t.tr("空格 / \(enter) 重试 · 0 原文 · Esc 返回", "Space / \(enter) retry · 0 original · Esc back")
                            : t.tr("空格 重试 · \(enter) 上屏原文 · Esc 返回", "Space retry · \(enter) insert original · Esc back")
            case .idle, .drafting:
                break
            }
            if composer.refineIsComposing {
                followUpComposing(
                    footer: t.tr(
                        "空格 选词 · \(shiftEnter) 按这句修改结果 · \(enter) 上屏 · Esc 清除拼音",
                        "Space picks · \(shiftEnter) refine · \(enter) insert · Esc clear the pinyin"),
                    into: &model)
            }
            PanelRedaction.annotate(
                &model, choices: choices, hidden: composer.showsSavedAnswer ? 0 : hidden, phase: composer.phase,
                language: language)
        } else if composer.voice != .off {
            if case .listening = composer.voice {
                (model.status, model.statusIcon) = (.hint(t.tr("正在听…", "Listening…")), .listening)
                model.footer = listeningFooter(composer)
            } else {
                (model.status, model.statusIcon) = (.hint(t.tr("识别中…", "Recognizing…")), .recognizing)
                model.footer =
                    composer.actsAfterVoice
                    ? t.tr("识别完就发送 · Esc 取消", "Sends once recognized · Esc cancel")
                    : t.tr("Esc 取消", "Esc cancel")
            }
            model.detail = composer.messages.mode(composer.inputLanguage)
        } else if composer.oneAt != nil {
            oneAtPanel(composer, into: &model)
        } else if composer.engineState.isComposing {
            let state = composer.engineState
            (model.rows, model.highlighted) = (state.candidates.map(Self.candidateRow), state.highlighted)
            model.horizontal = composer.horizontalCandidates
            let key = composer.actionKey
            if let command = composer.draftCommand {
                let action = t.action(
                    command, input: composer.textLanguage(config: config), config: config, draft: composer.draft, terms: terms,
                    text: config.writtenLanguage(of: composer.sentText) == .japanese ? composer.sentText : nil, commands: composer.commands)
                model.footer = t.tr("空格 选词 · \(name(key)) \(action)", "Space picks · \(name(key)) to \(action)")
            } else {
                model.footer =
                    SessionText.translateModeFooter(composer, language: language, terms: terms)
                    ?? composer.magicChord.map { MagicKeyText.pinyinFooter(chord: $0, language: language) }
                    ?? t.tr("空格 选词 · 开头打 @ 用命令", "Space picks · type @ first for commands")
                    .replacingOccurrences(of: "@", with: composer.commandTrigger)
            }
            if state.pageNumber > 0 || !state.isLastPage {
                model.detail = t.tr("第 \(state.pageNumber + 1) 页", "page \(state.pageNumber + 1)")
            }
            expandedCandidates(composer, into: &model)
        } else if composer.paletteQuery != nil {
            let first = composer.paletteFirstVisible, total = composer.paletteMatches.count
            model.rows = composer.paletteVisible.enumerated().map {
                Row(
                    label: String($0.offset + 1), text: $0.element.name,
                    comment: Self.withTrigger(
                        t.summary($0.element, status: $0.element.script.flatMap(scriptStatus), terms: terms),
                        composer.commandPrefix),
                    kind: .candidate, icon: IconToken.command($0.element))
            }
            model.highlighted = composer.paletteHighlighted - first
            if total > Composer.paletteRows { model.detail = "\(first + 1)–\(first + model.rows.count) / \(total)" }
            let matches = composer.paletteMatches, key = name(composer.actionKey)
            model.footer =
                matches.indices.contains(composer.paletteHighlighted)
                    && matches[composer.paletteHighlighted].script?.input == ScriptCommand.Input.none
                ? t.tr("\(key) 运行 · Tab / 空格 选 · Esc 取消", "\(key) run · Tab / Space pick · Esc cancel")
                : t.tr("\(enter) / Tab / 空格 选 · Esc 取消", "\(enter) / Tab / Space pick · Esc cancel")
        } else if let list = composer.currentList {
            let choices = Composer.itemChoicesForPanel(list.items)
            model.rows = choices.map {
                Row(
                    label: $0.label, text: SessionText.preview($0.text), comment: $0.detail.map { SessionText.preview($0) } ?? "",
                    kind: $0.label.isEmpty ? .original : .candidate, pickable: Self.picks($0))
            }
            model.highlighted = composer.listItem == nil ? nil : composer.listHighlight
            pagedFrom = composer.listFirstShown
            if list.items.isEmpty { model.status = .hint(t.tr("没有结果", "No results")) }
            let key = name(composer.actionKey)
            model.footer = t.tr(
                "\(key) 选中这一项 · ↑↓ 选择 · Tab 补全 · \(copy) 复制 · Esc 取消",
                "\(key) pick · ↑↓ choose · Tab complete · \(copy) copy · Esc cancel")
        } else if !composer.currentLiveResults.isEmpty {
            model.rows = composer.currentLiveResults.map { result in
                let row = SessionText.openRow(result, language: language, terms: terms)
                return Row(
                    label: result.isFolder ? "›" : "", text: row.text, comment: row.comment, kind: .candidate,
                    icon: IconToken.item(result))
            }
            model.highlighted = composer.liveHighlight
            pagedFrom = composer.liveFirstShown
            model.footer =
                composer.opensLiveResult
                ? t.tr(
                    "\(enter) 打开 · Tab 补全路径 · ↑↓ 选择 · \(copy) 复制路径 · Esc 取消",
                    "\(enter) open · Tab complete path · ↑↓ choose · \(copy) copy path · Esc cancel")
                : t.tr(
                    "\(enter) 列出来选 · Tab 补全路径 · ↑↓ 选择 · \(copy) 复制路径 · Esc 取消",
                    "\(enter) pick from a list · Tab complete path · ↑↓ choose · \(copy) copy path · Esc cancel")
        } else if composer.recipientQuery != nil {
            let found = composer.currentRecipients
            model.rows = found.enumerated().map { index, recipient in
                Row(
                    label: String(index + 1), text: recipient.displayName,
                    comment: recipient.name.isEmpty ? t.tr("直接发送到这个号码 / 邮箱", "send to this number / email") : recipient.handle,
                    kind: .candidate)
            }
            model.highlighted = found.isEmpty ? nil : composer.recipientHighlight
            pagedFrom = composer.recipientFirstShown
            if let note = composer.recipientNote { model.status = .hint(note) }
            model.footer = t.tr("\(enter) / Tab 选收件人 · ↑↓ 选择 · Esc 取消", "\(enter) / Tab pick the recipient · ↑↓ choose · Esc cancel")
        } else if !composer.questionMatches.isEmpty || !composer.questionAskRows.isEmpty {
            questionPanel(composer, into: &model)
        } else if !composer.draft.isEmpty {
            model.status = .hint(SessionText.draftHint(composer, config: config.applying(app: app), language: language, terms: terms))
            model.footer =
                composer.selection != nil
                ? t.tr(
                    "\(paste) 粘贴 · \(backspace) 删字 · Esc 取消，选中的文字不变",
                    "\(paste) paste · \(backspace) delete · Esc cancel, the selection stays")
                : t.tr("\(paste) 粘贴 · \(backspace) 删字 · Esc 清除", "\(paste) paste · \(backspace) delete · Esc clear")
        }
        let line = t.tr("修改 › ", "refine › ")
        model.input =
            composer.refineLine.map { PanelModel.Input(prompt: line, text: $0, caret: $0.count) }
            ?? SessionText.panelInput(composer)
        model.header =
            [SessionText.selectionHeader(composer, language: language)].compactMap { $0 }
            + SessionText.attachmentHeader(composer, language: language, terms: terms)
            + [SessionText.refineHeader(composer, language: language)].compactMap { $0 }
        candidatesLine(composer, into: &model)
        var firstRow = 0
        if let first = pagedFrom, ListPage.turns(model.rows.count) {
            let count = model.rows.count, window = ListPage.window(first: first, count: count)
            model.rows = Array(model.rows[window])
            model.highlighted = model.highlighted.flatMap { window.contains($0) ? $0 - window.lowerBound : nil }
            firstRow = window.lowerBound
            model.detail = [ListPage.position(window, count: count), model.detail].compactMap { $0 }.joined(separator: " · ")
            pageKeys(&model)
        }
        for index in model.rows.indices where composer.oneAt == nil || model.rows[index].pickable {
            model.rows[index].choice = firstRow + index
        }
        model.detail = notice ?? detail(model.detail, whileReading: composer)
        if composer.inModeComposition { model.chip = chip().map { PanelModel.Chip($0, language: language) } }
        return model
    }

    private func pageKeys(_ model: inout PanelModel) {
        let keys = t.tr("← → 翻页", "← → page")
        var parts = model.footer.isEmpty ? [] : model.footer.components(separatedBy: " · ")
        parts.insert(keys, at: parts.firstIndex { $0.hasPrefix("↑↓") }.map { $0 + 1 } ?? min(1, parts.count))
        model.footer = parts.joined(separator: " · ")
        if !model.hints.isEmpty {
            model.hints.insert(PanelModel.Hint("← →", t.tr("翻页", "page")), at: min(1, model.hints.count));
            if model.hints.count > 3 { model.hints.removeAll { $0.key == "Esc" } }
        }
    }

    func candidatesLine(_ composer: Composer, into model: inout PanelModel) {
        guard composer.engineState.isComposing, !composer.engineState.candidates.isEmpty,
            composer.oneAt != nil || composer.refineIsComposing
        else { return }
        model.candidates = composer.engineState.candidates.map { "\($0.label) \($0.text)" }.joined(separator: "   ")
        model.candidatesHighlighted = composer.engineState.highlighted
        model.candidatesHint = PanelModel.Hint(t.tr("空格", "Space"), t.tr("选词", "picks a word"))
    }

    func followUpComposing(footer: String, into model: inout PanelModel) {
        let space = t.tr("空格", "Space")
        model.footer = footer
        model.hints = PanelModel(footer: footer).footerHints.hints.filter { $0.key != space }
    }

    private static func picks(_ choice: Composer.Choice) -> Bool {
        if case let .item(item) = choice.kind { return item.valid }
        return true
    }

    public static func chipModel(_ chip: TranslateMode.Chip, notice: String?, language: String) -> PanelModel {
        let t = InterfaceWords(language: language)
        var model = PanelModel()
        model.chip = PanelModel.Chip(chip, language: language)
        model.rows = (chip.choices ?? []).enumerated().map {
            PanelModel.Row(
                label: chip.checks($0.element) ? "✓" : "", text: t.name($0.element, typing: chip.chinese), kind: .candidate,
                choice: $0.offset)
        }
        if let notice { model.status = .hint(notice) }
        return model
    }
}

public enum PanelRedaction {
    public static func hiddenLine(_ count: Int, language: String) -> String {
        let t = InterfaceWords(language: language)
        return count == 1
            ? t.tr("已对 AI 隐藏 1 项", "1 item hidden from the AI")
            : t.tr("已对 AI 隐藏 \(count) 项", "\(count) items hidden from the AI")
    }

    public static func changed(language: String) -> String {
        InterfaceWords(language: language).tr("⚠ 占位符被改动", "⚠ placeholder changed")
    }

    public static func annotate(
        _ model: inout PanelModel, choices: [Composer.Choice], hidden: Int, phase: Composer.Phase,
        language: String
    ) {
        guard hidden > 0 else { return }
        switch phase {
        case .translating, .choosing: break
        default: return
        }
        let changed = changed(language: language)
        let original = choices.first { $0.kind == .original }?.text ?? ""
        for (index, choice) in choices.enumerated()
        where model.rows.indices.contains(index) && choice.kind != .original
            && choice.isComplete && Redaction.isAltered(choice.text, original: original)
        {
            let comment = model.rows[index].comment
            model.rows[index].comment = comment.isEmpty ? changed : comment + " · " + changed
        }
        model.detail = [hiddenLine(hidden, language: language), model.detail].compactMap { $0 }.joined(separator: " · ")
    }
}

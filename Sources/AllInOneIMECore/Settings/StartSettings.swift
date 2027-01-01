import Foundation

public final class StartSettings: Sendable {
    public static let examples = ["200*15%", "明天下午三点开会", "notepad"]

    private let setup: Locked<ChineseSetup>
    let type: @Sendable (String) -> Void

    public init(chinese: ChineseSetup, type: @escaping @Sendable (String) -> Void) {
        (setup, self.type) = (Locked(initialState: chinese), type)
    }

    var chinese: ChineseSetup { setup.withLock { $0 } }

    func chose(_ typing: ChineseTyping) { setup.withLock { $0 = .chosen(typing) } }
}

extension ChineseTyping {
    var settingsValue: String { "\(scheme.rawValue) \(characters.rawValue)" }
}

extension SettingsSchema {
    static let startChineseField = "start.chinese"

    mutating func startSection() -> SettingsDocument.Section {
        SettingsDocument.Section(id: "start", title: tr("开始使用 AllInOneIME", "Get started with AllInOneIME"), fields: startFields())
    }

    mutating func startFields() -> [Field] {
        guard let start else { return [] }
        var fields: [Field] = []
        startChinese(start, &fields)
        let ready = aiFacts(sessionAvailability ?? [:]).status(config.ai, config: config).isReady
        add(Field(id: "start.ai", kind: .info, label: tr("接上 AI", "Connect an AI"), value: .bool(ready)), to: &fields)
        var examples = Field(id: "start.try", kind: .items, label: tr("试一试", "Try it"))
        examples.actions = [SettingsAction.typeExample]
        examples.items = StartSettings.examples.map {
            SettingsDocument.Item(id: $0, title: config.commandPrefix + $0, actions: [SettingsAction.typeExample])
        }
        answer(examples.id) { action in
            start.type(action.item ?? "")
            return nil
        }
        add(examples, to: &fields)
        return fields
    }

    private mutating func startChinese(_ start: StartSettings, _ fields: inout [Field]) {
        let current = ChineseTyping(scheme: config.typedPinyin, characters: config.typedChinese)
        var setup = start.chinese
        if case .chosen = setup { setup = .chosen(current) }
        guard let line = ChineseStartLine.make(setup, pack: startPack, language: UIText.language) else { return }
        let offered = line.choices.isEmpty ? Self.ways(from: current) : Self.ways(from: line)
        var field = Field(id: Self.startChineseField, kind: .choice, label: line.changeTitle ?? line.actionTitle ?? line.chooseTitle)
        (field.status, field.help) = (line.text, line.help)
        if case .chosen = setup { field.value = .string(current.settingsValue) }
        field.choices = offered.map { Choice($0.typing.settingsValue, $0.title) }
        if line.action == .retry { field.actions = [SettingsAction.retry] }
        fields.append(field)
        let store = store
        setters[field.id] = { value in
            guard let typing = offered.first(where: { value.string == $0.typing.settingsValue })?.typing else { return }
            store.config.setChinese(typing)
            start.chose(typing)
        }
    }

    private var startPack: ChineseStartLine.Pack {
        switch languagePacks[.chinese]?.state() {
        case let .downloading(share): .downloading(share)
        case let .failed(reason): .failed(reason)
        case .installed: .ready
        case .missing, .off, nil: .missing
        }
    }

    private typealias Way = (typing: ChineseTyping, title: String)

    private static func schemes(of typing: ChineseTyping) -> [Way] {
        PinyinScheme.shuangpin.map { (typing.changed(to: $0), $0.name(in: UIText.language)) }
    }

    private static func ways(from current: ChineseTyping) -> [Way] {
        TypingWay.allCases.flatMap { way in
            way == .shuangpin
                ? schemes(of: current) : [(current.changed(to: way.scheme(shuangpin: .xiaohe)), way.name(in: UIText.language))]
        }
    }

    private static func ways(from line: ChineseStartLine) -> [Way] {
        let onlyOne = line.choices.count > 3 && line.choices.filter(\.scheme.isShuangpin).count == 1
        return zip(line.choices, line.choiceTitles).flatMap { choice, title in
            onlyOne && choice.scheme.isShuangpin ? schemes(of: choice) : [(choice, title)]
        }
    }

    func startStrings() -> [String: String] {
        guard start != nil else { return [:] }
        let key = config.magicChord.map { MagicChord.name($0, language: UIText.language, terms: terms) } ?? config.commandPrefix
        return [
            "start.switch": tr("先切到 AllInOneIME", "Switch to AllInOneIME"),
            "start.switch.how": tr(
                "按 Win + 空格，或点任务栏右边的输入法图标，选 AllInOneIME。切过去以后，这里自己往下走。",
                "Press Win + Space, or click the input icon at the right of the taskbar and choose AllInOneIME. Once you have, this goes on by itself."
            ),
            "start.now": tr("现在的输入法：", "Keyboard now: "),
            "start.connect": tr("接上 AI", "Connect an AI"),
            "start.connect.how": tr(
                "登录后每天免费 200 次，不用自己的 AWS 或 API Key。", "Sign in for 200 free requests a day, with no AWS or API key of your own."),
            "start.own": tr("已经有自己的 AI？", "Already have your own AI?"),
            "start.own.use": tr("使用我自己的 AI…", "Use My Own AI…"),
            "start.type": tr("\(key) 后面，想说什么就打什么", "After \(key), type what you want"),
            "start.type.how": tr(
                "不用记命令。打完它会列出能帮你做的事，↑↓ 选一个，按 Enter 执行。在下面试一次。",
                "No commands to remember. Once you've typed, it lists what it can do; ↑↓ choose one, Enter does it. Try it below."),
            "start.skip": tr("跳过上手", "Skip"),
            "start.later": tr("稍后再说", "Later"),
            "start.done": tr("完成", "Done"),
        ]
    }
}

extension SettingsService {
    public var start: StartSettings? {
        get { hooks.withLock { $0.start } }
        set { hooks.withLock { $0.start = newValue } }
    }
}

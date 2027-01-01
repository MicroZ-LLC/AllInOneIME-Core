import Foundation

extension SettingsSchema {
    mutating func questions(_ fields: inout [Field]) {
        let store = store
        if let places = continuePlaces { add(places.field(terms), to: &fields) { places.set(Self.strings($0), in: store) } }
        add(
            toggle(
                "rememberQuestions", tr("记住最近的问题", "Remember recent questions"),
                UIText.triggered(
                    tr(
                        "@question 后面不打字就列出最近 \(QuestionHistory.limit) 个问题和答案；关掉会忘掉它们。",
                        "@question with nothing after it lists your last \(QuestionHistory.limit) questions and their answers; turning it off forgets them."
                    )), config.rememberQuestions),
            to: &fields
        ) { store.setRememberQuestions(Self.bool($0)) }
    }

    private var continuePlaces: ContinuePlaces? {
        agentInstalled.map { installed in
            ContinuePlaces(config: config) { [config] in installed($0, config.agentCommand) }
        }
    }
}

private struct ContinuePlaces {
    typealias Destination = ChatHandoff.Destination

    let config: Config
    let installed: (AgentKind) -> Bool
    private let list: [Destination]
    private let shown: [Int]

    init(config: Config, installed: @escaping (AgentKind) -> Bool) {
        (self.config, self.installed) = (config, installed)
        list = config.questionContinueIn ?? ChatHandoff.defaultList
        shown = ChatHandoff.shownIndices(list, picked: config.agent, installed: installed)
    }

    private var chosen: [Destination] { shown.map { list[$0] } }

    private var offered: [Destination] {
        let follows = list.contains(.atAgent)
        return Destination.allCases.filter { place in
            if Destination.buttonOnly.contains(place) || place == .claudeSession { return false }
            if chosen.contains(place) { return true }
            if place == .atAgent { return !follows && installed(config.agent) }
            return place.agent.map { installed($0) && !(follows && $0 == config.agent) } ?? true
        }
    }

    func field(_ terms: PlatformTerms) -> SettingsDocument.Field {
        let keys = terms.command(terms.enter)
        var field = SettingsDocument.Field(
            id: "questionContinueIn", kind: .choices, label: tr("对话接着在哪里聊", "Continue a conversation in"),
            help: UIText.triggered(
                tr(
                    "@question 或 AI 命令的对话里按 \(keys)，到这些地方接着聊；第一个是默认。",
                    "\(keys) in a conversation of @question or an AI command continues it in one of these; the first is the default.")),
            value: .array(chosen.map { .string($0.rawValue) }))
        field.choices = offered.map {
            SettingsDocument.Choice(
                $0.rawValue,
                SessionText.shortName($0, picked: config.agent, custom: config.agentCommand, language: UIText.language))
        }
        (field.ordered, field.minCount, field.maxCount) = (true, 1, offered.count)
        return field
    }

    func set(_ places: [String], in store: SettingsStore) {
        let edited = places.compactMap(Destination.init(rawValue:))
        guard !edited.isEmpty else { return }
        store.config.questionContinueIn = ChatHandoff.edited(list, shown: shown, to: edited, picked: config.agent)
    }
}

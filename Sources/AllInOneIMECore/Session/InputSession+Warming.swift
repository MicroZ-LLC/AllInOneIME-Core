import Foundation

extension InputSession {
    var modelAhead: String? {
        if let command = composer.draftCommand, Self.asksTheModel(command) { return command.name }
        if let (text, letters) = composer.oneAt {
            guard !text.isEmpty || letters != nil || composer.selection != nil else { return nil }
            let (rows, row) = (composer.oneAtRows, composer.oneAtHighlighted)
            guard rows.indices.contains(row), let command = Self.asksTheModel(rows[row]) else { return nil }
            return command.name
        }
        if composer.paletteQuery != nil {
            let (matches, row) = (composer.paletteMatches, composer.paletteHighlighted)
            if matches.indices.contains(row), Self.asksTheModel(matches[row]) { return matches[row].name }
        }
        return composer.translateMode != nil ? Self.translateAsYouType : nil
    }

    static let translateAsYouType = "\u{0}translate as you type"

    static func asksTheModel(_ command: Command) -> Bool { command.kind == .convert || command.kind == .generate }

    static func asksTheModel(_ row: OneAt.Action) -> Command? {
        switch row {
        case let .command(command), let .write(command): return asksTheModel(command) ? command : nil
        case .edit: return .improve
        case .askFront: return .question
        case .value, .open, .reminder, .insert, .lastResult, .chinese, .reselect: return nil
        }
    }

    func warmModelAhead() {
        let ahead = modelAhead
        guard ahead != modelWarmedFor else { return }
        modelWarmedFor = ahead
        if let ahead { warmModel(connection: ahead != Self.translateAsYouType) }
    }

    func warmModel(connection: Bool = true) {
        let config = services.loadSettings()
        guard !secureInputActive(), config.allowsAI(in: app) else { return }
        switch config.provider {
        case .apple:
            guard services.autocomplete.prewarmDue(at: services.uptime()) else { return }
            services.converter.prewarmOnDevice()
        case .hosted:
            return
        case .bedrock, .anthropic, .gemini, .openai:
            guard connection, services.warmsConnections, let target = Converter.warmTarget(config.provider, config: config) else { return }
            let (converter, focus) = (services.converter, fieldSession)
            tasks.start(nil) { post in
                if let head = converter.warmHead(for: target) { post(.warmDue(head, target: target, focus: focus)) }
            }
        }
    }

    func warmDue(_ head: WarmHead, target: WarmTarget, focus: Int) {
        let config = services.loadSettings()
        guard focus == fieldSession, services.warmsConnections, !secureInputActive(), config.allowsAI(in: app),
            Converter.warmTarget(config.provider, config: config) == target
        else { return }
        head.start()
    }

    static let questionPrewarmPause: TimeInterval = 0.3

    static func questionAhead(_ text: String?, selected: Bool) -> Bool {
        guard let text = text?.trimmingCharacters(in: .whitespaces), !selected else { return true }
        return text.count >= 5 || text.split(whereSeparator: \.isWhitespace).count >= 2
    }

    func prewarmQuestionSession() {
        let typed = composer.oneAtHighlighted == 0 ? composer.oneAt?.text : nil
        guard !composer.isLevelTwo, modelAhead == Command.question.name, Self.questionAhead(typed, selected: composer.selection != nil)
        else {
            if questionSessionWarmed { tasks.cancel(.questionPrewarm) }
            questionSessionWarmed = false
            return
        }
        guard !questionSessionWarmed else { return }
        questionSessionWarmed = true
        let config = services.loadSettings()
        let converter = services.converter
        guard let session = converter.questionSession(config), !secureInputActive(), config.allowsAI(in: app) else { return }
        let secureInput = SessionSendableBox(value: services.secureInputActive), requests = session.requests
        tasks.start(.questionPrewarm) { _ in
            try? await Task.sleep(nanoseconds: UInt64(Self.questionPrewarmPause * 1_000_000_000))
            guard !Task.isCancelled, !secureInput.value() else { return }
            converter.questionSessionsFollow(config)
            guard !Task.isCancelled, !secureInput.value() else { return }
            session.prewarm(ifRequestsAre: requests)
        }
    }
}

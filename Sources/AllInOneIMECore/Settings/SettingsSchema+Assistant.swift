import Foundation

extension SettingsSchema {
    static let assistantSection = "check"

    mutating func assistantFields() -> [Field] {
        guard let assistant else { return [] }
        let state = assistant.shown
        var fields: [Field] = []
        changeField(&fields, assistant, state)
        outcomeField(&fields, assistant, state)
        checkField(&fields, assistant, state)
        findingsField(&fields, assistant, state)
        return fields
    }

    private mutating func changeField(_ fields: inout [Field], _ assistant: SettingsAssistant, _ state: SettingsAssistant.State) {
        let help = tr(
            "写出想怎么改，比如「翻译成英文和法文」。这句话和现在的设置会发给你选的 AI，密钥不会；先给你看，点「应用」才改。",
            "Say what to change, such as \"translate into English and French\". The sentence and your settings go to the AI you chose, never a key; nothing changes until you press Apply."
        )
        var ask = Field(id: "assistant.ask", kind: .button, label: tr("用一句话改设置", "Change settings in a sentence"), help: help)
        ask.placeholder = tr("比如：候选横排", "e.g. candidates in a row")
        (ask.actions, ask.textActions) = (state.working ? ["ask", "cancel"] : ["ask"], ["ask"])
        (ask.running, ask.status) = (state.working ? true : nil, state.message)
        answer(ask.id) { action in
            guard action.name == "ask" else {
                assistant.cancelRequest()
                return nil
            }
            return assistant.ask(action.value?.string ?? "")
        }
        add(ask, to: &fields)
        guard let preview = state.preview else { return }
        var changes = Field(id: "assistant.changes", kind: .items, label: tr("要改的", "Changes"), help: preview.note)
        changes.status = preview.droppedKey ? Self.droppedKeyNote : nil
        changes.items = preview.rows.enumerated().map { Self.item($1, at: $0) }
        changes.actions = preview.canApply ? ["apply", "dismiss"] : ["dismiss"]
        answer(changes.id) { action in
            if action.name == "apply" { return assistant.apply() }
            assistant.cancelRequest()
            return nil
        }
        add(changes, to: &fields)
    }

    private static var droppedKeyNote: String {
        tr("别在这里打密钥：它没有发出去。密钥请在「AI」里填", "Don't type keys here: it wasn't sent. Add keys in AI.")
    }

    private static func item(_ row: AIConfig.Row, at index: Int) -> SettingsDocument.Item {
        let detail: String?
        switch row.status {
        case .change: detail = [row.old ?? "", row.new ?? ""].joined(separator: " → ")
        case let .refused(why): detail = why
        case .needsKey: detail = tr("点「应用」后在「AI」里填（不会发给 AI）", "add it in AI after Apply (never sent to the AI)")
        case .action: detail = nil
        }
        return SettingsDocument.Item(id: String(index), title: row.label, detail: detail, actions: [])
    }

    private mutating func outcomeField(_ fields: inout [Field], _ assistant: SettingsAssistant, _ state: SettingsAssistant.State) {
        guard let outcome = state.outcome else { return }
        var done = Field(id: "assistant.outcome", kind: .button, label: outcome)
        done.status = state.connection
        done.actions = assistant.canUndo ? ["undo", "done"] : ["done"]
        answer(done.id) { action in
            if action.name == "undo" { return assistant.undo() }
            assistant.dismiss()
            return nil
        }
        add(done, to: &fields)
    }

    private mutating func checkField(_ fields: inout [Field], _ assistant: SettingsAssistant, _ state: SettingsAssistant.State) {
        let help = tr(
            "检查安装、AI、语言包、扩展和更新，并测试一次连接。写了问题时，问题和检查结果会发给你选的 AI 来解释。",
            "Checks the setup, AI, language packs, extensions and updates, and tests the connection once. With a question, it and the results go to the AI you chose, to explain them."
        )
        var check = Field(id: "check.run", kind: .button, label: tr("哪里不对？", "Something wrong?"), help: help)
        check.placeholder = tr("遇到什么问题？（可选）", "What's wrong? (optional)")
        (check.actions, check.textActions) = (state.checking ? ["check.run", "cancel"] : ["check.run"], ["check.run"])
        (check.running, check.status) = (state.checking ? true : nil, state.explanation ?? Self.summary(state.findings))
        answer(check.id) { action in
            if action.name == SettingsAction.cancel { assistant.cancelCheck() } else { assistant.check(action.value?.string ?? "") }
            return nil
        }
        add(check, to: &fields)
    }

    static func summary(_ findings: [Doctor.Finding]) -> String? {
        let issues = findings.filter { $0.status != .ok }.count
        guard !findings.isEmpty else { return nil }
        if issues == 0 { return tr("一切正常", "Everything looks good") }
        return issues == 1 ? tr("有 1 项要看一下", "1 thing to look at") : tr("有 \(issues) 项要看一下", "\(issues) things to look at")
    }

    private mutating func findingsField(_ fields: inout [Field], _ assistant: SettingsAssistant, _ state: SettingsAssistant.State) {
        let all = Array(zip(SettingsAssistant.ids(state.findings), state.findings))
        var found = Field(id: "check.findings", kind: .items, label: tr("检查结果", "Results"))
        found.items = all.filter { $0.1.status != .ok }.map { Self.item($0.1, id: $0.0, state.recommended) }
        let fine = all.filter { $0.1.status == .ok }
        if !fine.isEmpty {
            let title =
                fine.count == all.count ? tr("一切正常", "Everything looks good") : tr("另外 \(fine.count) 项正常", "\(fine.count) more look good")
            var rest = SettingsDocument.Item(id: "fine", title: title, value: .object(["status": .string("ok")]), actions: [])
            rest.fields = fine.map { id, finding in
                Field(id: "check.fine.\(id)", kind: .info, label: finding.title, value: finding.detail.map { .string($0) })
            }
            found.items?.append(rest)
        }
        found.actions = ["probe"]
        answer(found.id) { action in
            guard let item = action.item else {
                assistant.probeIfDue()
                return nil
            }
            return assistant.fix(item, action.name)
        }
        add(found, to: &fields)
    }

    private static func item(_ finding: Doctor.Finding, id: String, _ recommended: [Doctor.Fix]) -> SettingsDocument.Item {
        var value: [String: JSON] = [
            "status": .string(finding.status == .problem ? "problem" : "warning"), "area": .string(finding.area.rawValue),
        ]
        if let summary = finding.summary { value["summary"] = .string(summary) }
        if let fix = finding.fix, recommended.contains(fix) { value["recommended"] = .bool(true) }
        return SettingsDocument.Item(
            id: id, title: finding.title, detail: finding.detail, value: .object(value),
            actions: [finding.fix?.action].compactMap { $0 })
    }

    mutating func answer(_ id: String, _ act: @escaping (SettingsAction) -> String?) {
        handlers[id] = { action in
            act(action).map { .failure(SettingsProblem(.failed, field: id, message: $0)) } ?? .success(SettingsActionOutcome())
        }
    }
}

extension SettingsAssistant {
    static func ids(_ findings: [Doctor.Finding]) -> [String] {
        var seen: [String: Int] = [:]
        return findings.map { finding in
            let about = [finding.area.rawValue, finding.fix?.action, finding.fix.map(\.target) ?? finding.title]
            let id = about.compactMap { $0 }.filter { !$0.isEmpty }.joined(separator: ".")
            let before = seen[id, default: 0]
            seen[id] = before + 1
            return before == 0 ? id : "\(id).\(before)"
        }
    }
}

extension Doctor.Fix {
    var target: String {
        switch self {
        case let .openPrivacy(pane): return "\(pane)"
        case let .downloadPack(language): return language.rawValue
        case let .openKeyField(provider): return provider.rawValue
        case let .copyCommand(command): return command
        case .openAppleIntelligenceSettings: return "appleIntelligence"
        case .resaveConfig: return "resave"
        case let .repairConfig(changes): return changes.map(\.key.path).joined(separator: ",")
        case .enableInputMethod, .turnOnAutocomplete, .checkForUpdates: return ""
        }
    }

    var action: String {
        switch self {
        case .enableInputMethod: return "fix.enableInputMethod"
        case .openPrivacy, .openAppleIntelligenceSettings: return "fix.openPrivacy"
        case .downloadPack: return "fix.downloadPack"
        case .repairConfig, .resaveConfig: return "fix.repairConfig"
        case .openKeyField(.hosted): return "fix.signIn"
        case .openKeyField: return "fix.openKeyField"
        case .turnOnAutocomplete: return "fix.turnOnAutocomplete"
        case .copyCommand: return "fix.copyCommand"
        case .checkForUpdates: return "fix.checkForUpdates"
        }
    }
}

extension SettingsService {
    public var assistant: SettingsAssistant? {
        get { hooks.withLock { $0.assistant } }
        set {
            let credentials = loadCredentials
            newValue?.attach(
                SettingsAssistant.Access(
                    url: store.configURL, keySource: { [weak self] in self?.keySource($0) ?? .none },
                    test: { await SettingsStore.testConnection($0, loadCredentials: credentials) },
                    changed: { [weak self] in self?.statusesChanged() }))
            hooks.withLock { $0.assistant = newValue }
        }
    }
}

extension AIConfigPrompt.Part {
    var isHere: Bool { self != .iCloudSync || Platform.current.terms.device == .mac }
}

extension AIConfig {
    static func iCloudSyncRow(_ value: JSONValue, in config: Config, env: Environment, text: Text) -> Row? {
        guard Platform.current.terms.device == .mac else {
            return Row(key: Key.iCloudSync.path, label: text.iCloudSyncLabel, status: .refused(text.notHere))
        }
        return checkICloudSync(value, in: config, env: env, text: text)
    }
}

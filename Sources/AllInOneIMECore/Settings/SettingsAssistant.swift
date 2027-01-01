import Foundation

public final class SettingsAssistant: Sendable {
    public struct Host: Sendable {
        var apps: @Sendable () async -> AIConfig.AppCatalog
        var packInstalled: @Sendable (Language) -> Bool
        var facts: @Sendable (Config, Doctor.Facts) async -> Doctor.Facts
        var perform: @Sendable (AIConfig.Action) -> Void

        public init(
            apps: @escaping @Sendable () async -> AIConfig.AppCatalog, packInstalled: @escaping @Sendable (Language) -> Bool,
            facts: @escaping @Sendable (Config, Doctor.Facts) async -> Doctor.Facts, perform: @escaping @Sendable (AIConfig.Action) -> Void
        ) {
            (self.apps, self.packInstalled, self.facts, self.perform) = (apps, packInstalled, facts, perform)
        }
    }

    struct Access: Sendable {
        var url: URL
        var keySource: @Sendable (Provider) -> APIKeys.Source
        var test: @Sendable (Config) async -> SettingsStore.TestStatus
        var changed: @Sendable () -> Void
    }

    struct State {
        var request = "", working = false, preview: AIConfig.Preview?, previewOf: Config?
        var message: String?, applied: AIConfig.Applied?, outcome: String?, connection: String?
        var findings: [Doctor.Finding] = [], checking = false, explanation: String?, recommended: [Doctor.Fix] = []
        var probed: Date?, tested: (config: Config, connection: Doctor.Facts.Connection)?
        var asking: Task<Void, Never>?, check: Task<Void, Never>?, asked = 0, checks = 0, tests = 0
        var access: Access?

        mutating func forgetsTest() { (connection, tests) = (nil, tests + 1) }
    }

    static let connectionTimeout: TimeInterval = 12
    static let probeEvery: TimeInterval = 2

    let host: Host
    private let service: AIConfigService
    private let doctor: DoctorService
    private let now: @Sendable () -> Date
    private let state = Locked(initialState: State())

    public init(
        host: Host, service: AIConfigService = AIConfigService(), doctor: DoctorService = DoctorService(),
        now: @escaping @Sendable () -> Date = { Date() }
    ) {
        (self.host, self.service, self.doctor, self.now) = (host, service, doctor, now)
    }

    var shown: State { state.withLock { $0 } }

    func attach(_ access: Access) { state.withLock { $0.access = access } }

    private var access: Access? { state.withLock { $0.access } }

    private func config(_ access: Access) -> Config { (try? Config.load(from: access.url)) ?? .default }

    @discardableResult
    private func change(_ body: (inout State) -> Bool) -> Bool {
        let (did, changed) = state.withLock { (body(&$0), $0.access?.changed) }
        if did { changed?() }
        return did
    }

    private func signedIn(_ provider: Provider, _ config: Config, _ access: Access) -> Bool {
        access.keySource(provider).sent(by: provider, in: config) != .none
    }

    private func environment(_ typed: String, _ config: Config, _ access: Access) async -> AIConfig.Environment {
        let models = [Provider.bedrock, .anthropic, .gemini, .openai].map { ($0, SuggestedModel.suggested(for: $0).map(\.id)) }
        let known = Dictionary(uniqueKeysWithValues: models)
        let keyed = Set(Provider.allCases.filter { $0 != .bedrock && $0 != .apple && signedIn($0, config, access) })
        return AIConfig.Environment(
            packInstalled: host.packInstalled, apps: await host.apps(), awsProfiles: { AIConfig.awsProfiles().map(\.name) },
            knownModels: { known[$0] ?? [] }, offeredProviders: Provider.offered.filter { $0 != .apple }, hasKey: { keyed.contains($0) },
            language: UIText.language, typedText: typed, iCloudDriveAvailable: { false })
    }

    func ask(_ typed: String) -> String? {
        let typed = typed.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !typed.isEmpty, let access else { return nil }
        let text = AIConfig.Text(language: UIText.language), keys = AIConfig.droppingKeys(typed)
        cancelRequest()
        if keys.dropped, keys.text.filter(\.isLetter).count < 2 { return text.droppedKey }
        change { state in
            (state.request, state.working, state.asked) = (keys.text, true, state.asked + 1)
            (state.message, state.outcome) = (nil, nil)
            state.forgetsTest()
            return true
        }
        let number = state.withLock { $0.asked }
        let task = Task { [self] in
            let config = config(access), env = await environment(keys.text, config, access)
            let aws = AIConfig.mentionsAWS(keys.text)
            let context = AIConfigPrompt.Context(
                config: config, knownModels: models(env), awsProfiles: aws ? env.awsProfiles() : [], offeredProviders: env.offeredProviders,
                installedPacks: Set(Language.allCases.filter(env.packInstalled)), showsAWSProfile: aws, apps: env.apps)
            do {
                let answer = try await service.ask(keys.text, context: context)
                show(answer.text, env, config: config, keys: (keys.dropped, keys.provider), number)
            } catch {
                finish(number) { $0.message = UIText.describe(error) }
            }
        }
        state.withLock { $0.asking = task }
        return nil
    }

    private func models(_ env: AIConfig.Environment) -> [Provider: [String]] {
        Dictionary(uniqueKeysWithValues: env.offeredProviders.map { ($0, env.knownModels($0)) })
    }

    private func finish(_ number: Int, _ body: (inout State) -> Void) {
        change { state in
            guard state.asked == number, state.working else { return false }
            state.working = false
            body(&state)
            return true
        }
    }

    private func show(
        _ answer: String, _ env: AIConfig.Environment, config: Config, keys: (dropped: Bool, provider: Provider?), _ number: Int
    ) {
        let proposal = try? AIConfig.parse(answer)
        let outcome = proposal.map { AIConfig.preview($0, config: config, environment: env, droppedKey: keys) } ?? .failure(.notUnderstood)
        finish(number) { state in
            switch outcome {
            case let .success(preview): (state.preview, state.previewOf) = (preview, config)
            case let .failure(failure):
                state.message = AIConfig.failureLine(failure, proposal: proposal, config: config, environment: env)
            }
        }
    }

    func cancelRequest() {
        change { state in
            state.asking?.cancel()
            let was = state.working || state.preview != nil
            (state.asking, state.working, state.preview, state.asked) = (nil, false, nil, state.asked + 1)
            return was
        }
    }

    func apply() -> String? {
        guard let access, let preview = state.withLock({ $0.preview }), preview.canApply else { return nil }
        let current = config(access)
        guard state.withLock({ $0.previewOf }) == current else {
            cancelRequest()
            return tr("设置在这期间改过，请再说一次", "The settings changed meanwhile: ask again")
        }
        let signsIn = preview.edits.contains(.autocomplete(true)) && !signedIn(.hosted, current, access)
        let edits = preview.edits.filter { !signsIn || $0 != .autocomplete(true) }
        var applied: AIConfig.Applied?
        do {
            if preview.actions.contains(.resaveConfig) { try Doctor.removeRepeatedLanguages(at: access.url) }
            if !edits.isEmpty { applied = try AIConfig.applying(edits, at: access.url, now: now()) }
        } catch { return tr("没有保存：", "Not saved: ") + UIText.describe(error) }
        for action in preview.actions where action != .resaveConfig { host.perform(action) }
        let done = preview.rows.filter { $0.action != nil }.map(\.label).joined(separator: tr("；", "; "))
        let said = [
            edits.isEmpty ? nil : AIConfig.Text(language: UIText.language).applied(edits.count),
            edits.isEmpty && !done.isEmpty ? tr("已完成：", "Done: ") + done : nil,
            signsIn ? tr("自动补全要先登录 AllInOneIME Cloud", "Autocomplete needs a sign-in to AllInOneIME Cloud first") : nil,
            preview.needsKey.map { AIConfig.Text(language: UIText.language).keyLabel($0) + tr("：在「AI」里填", ": add it in AI") },
        ]
        change { state in
            (state.preview, state.applied) = (nil, applied)
            state.forgetsTest()
            state.outcome = said.compactMap { $0 }.joined(separator: tr("。", ". "))
            return true
        }
        if preview.changesProvider { testConnection(access) }
        probe()
        return nil
    }

    private func testConnection(_ access: Access) {
        var number = 0
        change { state in
            state.forgetsTest()
            state.connection = tr("正在测试连接…", "Testing the connection…")
            number = state.tests
            return true
        }
        let config = config(access)
        Task { [self, number] in
            let (ok, line) = Self.line(await access.test(config))
            change { state in
                guard state.tests == number else { return false }
                state.connection = (ok ? tr("✓ 连接正常：", "✓ Connection works: ") : tr("✗ 连接失败：", "✗ Connection failed: ")) + line
                return true
            }
        }
    }

    private static func line(_ status: SettingsStore.TestStatus) -> (ok: Bool, line: String) {
        switch status {
        case let .passed(line): return (true, line.replacingOccurrences(of: "\n", with: " · "))
        case let .failed(line): return (false, line)
        case .idle, .running: return (false, "")
        }
    }

    var canUndo: Bool { state.withLock { $0.applied }?.canUndo(at: now()) == true }

    func undo() -> String? {
        let text = AIConfig.Text(language: UIText.language)
        guard let access, let applied = state.withLock({ $0.applied }) else { return text.nothingToUndo }
        do {
            let report = try AIConfig.undoing(applied, at: access.url, now: now())
            change { state in
                state.applied = nil
                state.forgetsTest()
                state.outcome = report.map { text.undone(skipped: $0.skipped) } ?? text.nothingToUndo
                return true
            }
            probe()
            return nil
        } catch { return tr("没能撤销：", "Couldn't undo: ") + UIText.describe(error) }
    }

    func dismiss() {
        change { state in
            (state.outcome, state.applied, state.message) = (nil, nil, nil)
            state.forgetsTest()
            return true
        }
    }

    func probe() { run(question: nil) }

    func probeIfDue() {
        let last = state.withLock { ($0.checking, $0.probed) }
        guard !last.0, last.1.map({ abs(now().timeIntervalSince($0)) >= Self.probeEvery }) ?? true else { return }
        probe()
    }

    func check(_ question: String) { run(question: AIConfig.droppingKeys(question.trimmingCharacters(in: .whitespacesAndNewlines)).text) }

    func cancelCheck() {
        change { state in
            state.check?.cancel()
            defer { (state.checking, state.checks) = (false, state.checks + 1) }
            return state.checking
        }
    }

    private func run(question: String?) {
        guard let access else { return }
        let number = state.withLock { state -> Int? in
            guard question != nil || !state.checking else { return nil }
            state.check?.cancel()
            (state.checking, state.checks, state.probed) = (question != nil, state.checks + 1, now())
            if question != nil { (state.explanation, state.recommended) = (nil, []) }
            return state.checks
        }
        guard let number else { return }
        if question != nil { access.changed() }
        let task = Task { [self] in
            var facts = withTested(await facts(access))
            keep(facts, number)
            if let question {
                if Doctor.canTestConnection(facts), let config = facts.config {
                    facts.connection = .running
                    keep(facts, number)
                    facts.connection = await connection(config, access)
                    guard remembers((config, facts.connection), number) else { return }
                    keep(facts, number)
                }
                if !question.isEmpty, isNewest(number) { await explain(question, facts, number) }
            }
            change { state in
                guard state.checks == number else { return false }
                defer { state.checking = false }
                return state.checking
            }
        }
        state.withLock { if $0.checks == number { $0.check = task } }
    }

    private func isNewest(_ number: Int) -> Bool { state.withLock { $0.checks == number } }

    private func remembers(_ tested: (config: Config, connection: Doctor.Facts.Connection), _ number: Int) -> Bool {
        state.withLock { state in
            guard state.checks == number else { return false }
            state.tested = tested
            return true
        }
    }

    private func facts(_ access: Access) async -> Doctor.Facts {
        var facts = Doctor.Facts()
        facts.unchecked = [.inputMethod, .appleIntelligence, .secureInput, .iCloudSync]
        facts.configData = try? Data(contentsOf: access.url)
        do {
            let isNew = facts.configData == nil && !FileManager.default.fileExists(atPath: access.url.path)
            let config = try isNew ? Config.default : Config.load(from: access.url)
            facts.config = config
            for provider in Provider.allCases where provider != .bedrock && provider != .apple {
                facts.keySaved[provider] = signedIn(provider, config, access)
            }
            if config.provider == .bedrock {
                let status = AWSCredentialResolver.shared.status(profile: config.awsProfile)
                facts.awsStatus = status
                facts.awsProfile =
                    status.isReady
                    ? .success(status.region ?? "us-east-1")
                    : .failure(Doctor.ProbeError(UIText.describe(status.problem ?? AWSCredentialError.profileNotFound(status.profile))))
            }
        } catch { facts.configError = UIText.describe(error) }
        return await host.facts(facts.config ?? .default, facts)
    }

    private func withTested(_ facts: Doctor.Facts) -> Doctor.Facts {
        guard let tested = state.withLock({ $0.tested }), tested.config == facts.config else { return facts }
        var facts = facts
        facts.connection = tested.connection
        return facts
    }

    private func connection(_ config: Config, _ access: Access) async -> Doctor.Facts.Connection {
        let status = try? await AIConfigService.withTimeout(Self.connectionTimeout) { await access.test(config) }
        guard let status else {
            let seconds = Int(Self.connectionTimeout)
            return .failed(tr("\(seconds) 秒内没有回应", "no answer within \(seconds) s"))
        }
        let (ok, line) = Self.line(status)
        return ok ? .ok(line) : .failed(line)
    }

    private func explain(_ question: String, _ facts: Doctor.Facts, _ number: Int) async {
        let english = Doctor.findings(facts, chinese: false)
        let said: (String, [Doctor.Fix]), failed = tr("没能问 AI：", "Couldn't ask the AI: ")
        do {
            guard let config = facts.config else { return tell((failed + (facts.configError ?? ""), []), number) }
            let answer = try await doctor.ask(question, findings: english, config: config)
            let note = answer.onDevice ? "" : tr("（由你选的 AI 服务回答）", " (answered by your AI provider)")
            said = (answer.explanation + note, answer.fixes.compactMap { english.indices.contains($0) ? english[$0].fix : nil })
        } catch { said = (failed + UIText.describe(error), []) }
        tell(said, number)
    }

    private func tell(_ said: (String, [Doctor.Fix]), _ number: Int) {
        change { state in
            guard state.checks == number else { return false }
            (state.explanation, state.recommended) = said
            return true
        }
    }

    private func keep(_ facts: Doctor.Facts, _ number: Int) {
        let findings = Doctor.findings(facts, language: UIText.language)
        change { state in
            guard state.checks == number, state.findings != findings else { return false }
            state.findings = findings
            return true
        }
    }

    func fix(_ id: String, _ action: String) -> String? {
        let found = state.withLock { $0.findings }
        guard let access, let fix = zip(Self.ids(found), found).first(where: { $0.0 == id })?.1.fix, fix.action == action else {
            return nil
        }
        switch fix {
        case .repairConfig, .resaveConfig, .turnOnAutocomplete:
            cancelRequest()
            let config = config(access), number = state.withLock { $0.asked }
            Task { [self] in
                let env = await environment("", config, access)
                let preview = Doctor.fixPreview([fix], config: config, environment: env)
                change { state in
                    guard state.asked == number else { return false }
                    (state.preview, state.previewOf) = (preview, config)
                    state.message = preview == nil ? tr("没有要修的", "Nothing to fix") : nil
                    return true
                }
            }
        case .openKeyField: break
        case .enableInputMethod: host.perform(.enableInputMethod)
        case let .openPrivacy(pane): host.perform(.openPrivacy(pane))
        case let .downloadPack(language): host.perform(.downloadPack(language))
        case .openAppleIntelligenceSettings: host.perform(.openAppleIntelligenceSettings)
        case .checkForUpdates: host.perform(.checkForUpdates)
        case let .copyCommand(command): host.perform(.copyCommand(command))
        }
        return nil
    }
}

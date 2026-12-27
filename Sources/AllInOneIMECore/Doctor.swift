import Foundation

public enum Doctor {
    public enum Status: Int, Comparable, Sendable {
        case problem, warning, ok

        public static func < (a: Status, b: Status) -> Bool { a.rawValue < b.rawValue }

        public var mark: String {
            switch self {
            case .problem: return "✗"
            case .warning: return "⚠"
            case .ok: return "✓"
            }
        }
    }

    public enum Area: String, CaseIterable, Sendable {
        case inputMethod, provider, connection, appleIntelligence, permissions, secureInput, languagePacks, config, extensions,
            updates, iCloudSync, recentErrors
    }

    public enum PrivacyPane: String, Equatable, Sendable {
        case accessibility = "Privacy_Accessibility", microphone = "Privacy_Microphone", automation = "Privacy_Automation"
        case keyboard = "Keyboard"
    }

    public enum Fix: Equatable, Sendable {
        case enableInputMethod
        case openPrivacy(PrivacyPane)
        case downloadPack(Language)
        case repairConfig([AIConfig.Change])
        case resaveConfig, turnOnAutocomplete
        case openKeyField(Provider)
        case copyCommand(String)
        case openAppleIntelligenceSettings
        case checkForUpdates
    }

    public struct Finding: Equatable, Sendable {
        public var area: Area
        public var status: Status
        public var title: String
        public var detail: String?
        public var fix: Fix?
        public var summary: String?

        public init(area: Area, status: Status, title: String, detail: String? = nil, fix: Fix? = nil, summary: String? = nil) {
            self.area = area
            self.status = status
            self.title = title
            self.detail = detail
            self.fix = fix
            self.summary = summary
        }

        public func text(chinese: Bool) -> String {
            status.mark + " " + title + (detail.map { " — " + $0 } ?? "")
        }
    }

    public struct Facts: Equatable, Sendable {
        public struct InputMethod: Equatable, Sendable {
            public var registered = true, enabled = true, listed = true, selectable = true, selected = false
            public var version = AppVersion.string
            public init() {}
        }

        public enum Permission: Equatable, Sendable { case granted, denied, notDetermined, unknown }

        public enum Pack: Equatable, Sendable { case installed, missing, damaged, downloading, outdated, lacksFiles }

        public enum Connection: Equatable, Sendable {
            case notRun
            case running
            case ok(String)
            case failed(String)
        }

        public struct Updates: Equatable, Sendable {
            public var version = AppVersion.string
            public var available: String?
            public var checkEnabled = true
            public var lastError: String?
            public init() {}
        }

        public var inputMethod = InputMethod()
        public var config: Config?
        public var configData: Data?
        public var configError: String?
        public var keySaved: [Provider: Bool] = [:]
        public var awsProfile: Result<String, ProbeError>?
        public var awsStatus: AWSProfileStatus?
        public var apple: AppleModelAvailability = .unsupportedSystem
        public var connection: Connection = .notRun
        public var accessibility: Permission = .unknown
        public var microphone: Permission = .unknown
        public var fnKey: FnKeyAction?
        public var automation: [String: Permission] = [:]
        public var secureInput: String?
        public var packs: [Language: Pack] = [:]
        public var skippedExtensions: [String] = []
        public var pluginErrors: [String] = []
        public var updates = Updates()
        public var recentErrors: [String] = []
        public var iCloudSync = ICloudSyncFacts()
        public var unchecked: Set<Area> = []

        public init() {}
    }

    public struct ProbeError: Error, Equatable, Sendable {
        public var message: String
        public init(_ message: String) { self.message = message }
    }

    public static func findings(_ facts: Facts, language: String) -> [Finding] {
        let t = Words(language: language)
        var out: [Finding] = []
        out += inputMethod(facts, t)
        out += provider(facts, t)
        out += configFindings(data: facts.configData, error: facts.configError, config: facts.config, language: language)
        out += permissions(facts, t)
        if let owner = facts.secureInput {
            out.append(
                Finding(
                    area: .secureInput, status: .warning, title: t.tr("安全输入开着（\(owner)）", "Secure input is on (\(owner))"),
                    detail: t.tr(
                        "关掉之前不会把文字发给 AI；关掉密码框或那个 App 的安全输入",
                        "nothing goes to the AI until it's off: leave the password field, or that app")))
        } else {
            out.append(Finding(area: .secureInput, status: .ok, title: t.tr("安全输入没开", "Secure input is off")))
        }
        out += packs(facts, t)
        out += extensions(facts, t)
        out += updates(facts, t)
        out += iCloudSync(facts, t)
        let errors = facts.recentErrors.filter { !isOtherLogLines($0) && !isResolvedLogEvent($0) }.count
        let logDetail = facts.recentErrors.map { localizedLogEvent($0, t) }.joined(separator: t.tr("；", "; "))
        if facts.recentErrors.isEmpty {
            out.append(Finding(area: .recentErrors, status: .ok, title: t.tr("最近的日志里没有错误", "No recent errors in the logs")))
        } else if errors == 0 {
            let resolvedOnly = facts.recentErrors.allSatisfy(isResolvedLogEvent)
            out.append(
                Finding(
                    area: .recentErrors, status: resolvedOnly ? .ok : .warning,
                    title: resolvedOnly
                        ? t.tr("之前的 Rime 错误已解决", "An earlier Rime error is resolved")
                        : t.tr("日志里有别的记录", "Other lines in the logs"), detail: logDetail))
        } else {
            out.append(
                Finding(
                    area: .recentErrors, status: .warning,
                    title: errors == 1
                        ? t.tr("最近的日志里有 1 个错误", "1 recent error in the logs")
                        : t.tr("最近的日志里有 \(errors) 个错误", "\(errors) recent errors in the logs"),
                    detail: logDetail))
        }
        out = out.filter { !facts.unchecked.contains($0.area) }.map { finding in
            var finding = finding
            finding.title = scrub(finding.title)
            finding.detail = finding.detail.map { scrub($0) }
            return finding
        }
        return ordered(out)
    }

    public static func findings(_ facts: Facts, language: String, keeping before: [Finding]) -> [Finding] {
        ordered(findings(facts, language: language) + before.filter { facts.unchecked.contains($0.area) })
    }

    static func ordered(_ findings: [Finding]) -> [Finding] {
        let order = Area.allCases
        return findings.enumerated().sorted { a, b in
            (a.element.status, order.firstIndex(of: a.element.area) ?? 0, a.offset)
                < (b.element.status, order.firstIndex(of: b.element.area) ?? 0, b.offset)
        }.map(\.element)
    }

    public static func findings(_ facts: Facts, chinese: Bool) -> [Finding] {
        findings(facts, language: InterfaceLanguage.code(chinese: chinese))
    }

    static func inputMethod(_ facts: Facts, _ t: Words) -> [Finding] {
        let im = facts.inputMethod
        func problem(_ title: String, _ status: Status = .problem) -> [Finding] {
            [
                Finding(
                    area: .inputMethod, status: status, title: title, detail: t.tr("可以重新启用", "it can be enabled again"),
                    fix: .enableInputMethod)
            ]
        }
        if !im.registered { return problem(t.tr("输入法没有注册", "The input method isn't registered")) }
        if !im.enabled { return problem(t.tr("输入法没有启用", "The input method isn't enabled")) }
        if !im.listed {
            return problem(
                t.tr(
                    "输入法不在你的输入法列表里（⌃空格切换不到它）",
                    "The input method isn't in your input sources (Ctrl-Space doesn't reach it)"), .warning)
        }
        if !im.selectable { return problem(t.tr("输入法现在不能选", "The input method can't be selected now"), .warning) }
        return [
            Finding(
                area: .inputMethod, status: .ok,
                title: t.tr("AllInOneIME \(im.version) 已安装并启用", "AllInOneIME \(im.version) is installed and enabled"),
                detail: im.selected ? t.tr("正在使用", "in use now") : nil)
        ]
    }

    static func provider(_ facts: Facts, _ t: Words) -> [Finding] {
        guard let config = facts.config else { return [] }
        var out: [Finding] = []
        if let agent = config.ai.agent {
            let fast = config.fastProvider(ready: { canTestConnection(facts, provider: $0) }, apple: facts.apple)
            let text = AIConfig.Text(language: t.language)
            out.append(
                Finding(
                    area: .provider, status: .ok, title: t.tr("AI：", "AI: ") + agent.displayName,
                    detail: fast.map { t.tr("要快的用 \(text.provider($0))", "what has to be fast uses \(text.provider($0))") }
                        ?? t.tr("没有更快的 AI：改写、翻译也走它，会慢一些", "no faster AI: rewriting and translating use it too, more slowly")))
            return out + autocomplete(facts, config, t)
        }
        let name = AIConfig.Text(language: t.language).provider(config.provider)
        let label = t.tr("AI 服务：", "AI provider: ") + name
        switch config.provider {
        case .apple:
            if facts.apple == .available {
                out.append(Finding(area: .provider, status: .ok, title: label, detail: t.tr("这台 Mac 上可以用", "ready on this Mac")))
            } else {
                let fixable = facts.apple == .appleIntelligenceNotEnabled || facts.apple == .modelNotReady
                out.append(
                    Finding(
                        area: .provider, status: .problem, title: label, detail: t.appleReason(facts.apple),
                        fix: fixable ? .openAppleIntelligenceSettings : nil))
            }
        case .bedrock:
            out += bedrockProfile(facts, config: config, label: label, t)
        case .anthropic, .gemini, .openai, .hosted:
            if facts.keySaved[config.provider] == true {
                out.append(
                    Finding(
                        area: .provider, status: .ok, title: label,
                        detail: config.provider == .hosted ? t.tr("已登录", "signed in") : t.tr("已保存 API key", "API key saved")))
            } else {
                out.append(
                    Finding(
                        area: .provider, status: .problem, title: label,
                        detail: config.provider == .hosted
                            ? t.tr("需要登录：在设置里登录", "needs a sign-in: sign in in Settings")
                            : t.tr("需要 API key：在设置里填（不会发给 AI）", "needs an API key: add it in Settings (never sent to the AI)"),
                        fix: .openKeyField(config.provider)))
            }
        }
        switch facts.connection {
        case .notRun: break
        case .running:
            out.append(Finding(area: .connection, status: .warning, title: t.tr("正在测试连接…", "Testing the connection…")))
        case let .ok(line):
            out.append(Finding(area: .connection, status: .ok, title: t.tr("连接正常", "The connection works"), detail: line))
        case let .failed(line):
            out.append(Finding(area: .connection, status: .problem, title: t.tr("连接失败", "The connection failed"), detail: line))
        }
        if config.provider != .apple, facts.apple != .unsupportedSystem {
            if facts.apple == .available {
                out.append(
                    Finding(
                        area: .appleIntelligence, status: .ok,
                        title: t.tr("Apple 智能可以用", "Apple Intelligence is ready"),
                        detail: t.tr("设置里的「修改：」和「排查问题」在本机处理", "Settings' “Change:” and Troubleshoot are handled on this Mac")))
            } else {
                let fixable = facts.apple == .appleIntelligenceNotEnabled
                out.append(
                    Finding(
                        area: .appleIntelligence, status: .warning,
                        title: t.tr("Apple 智能不能用", "Apple Intelligence isn't available"),
                        detail: t.appleReason(facts.apple)
                            + t.tr(
                                "；设置里的「修改：」和「排查问题」会发给你选的 AI 服务",
                                "; Settings' “Change:” and Troubleshoot go to your AI provider"),
                        fix: fixable ? .openAppleIntelligenceSettings : nil))
            }
        }
        return out + autocomplete(facts, config, t)
    }

    static func bedrockProfile(_ facts: Facts, config: Config, label: String, _ t: Words) -> [Finding] {
        let status = facts.awsStatus
        let kind = status?.kind.map { " (" + $0.label(language: t.language) + ")" } ?? ""
        let fix = status?.fixCommand.map(Fix.copyCommand)
        switch facts.awsProfile {
        case let .success(region)?:
            let held =
                status.flatMap { $0.kind?.refreshes == true ? $0.credentials(language: t.language) : nil }
                ?? t.tr("找到了密钥", "credentials found")
            var out = [
                Finding(
                    area: .provider, status: .ok, title: label,
                    detail: t.tr(
                        "profile \(config.awsProfile)\(kind)，区域 \(config.region ?? region)，\(held)",
                        "profile \(config.awsProfile)\(kind), region \(config.region ?? region), \(held)"))
            ]
            if let problem = status?.problem {
                out.append(
                    Finding(
                        area: .provider, status: .warning,
                        title: t.tr("AWS 凭证下次刷新会失败", "AWS credentials: the next refresh will fail"),
                        detail: problem.message(language: t.language), fix: problem.fixCommand.map(Fix.copyCommand)))
            }
            if let failed = status?.lastError, failed != status?.problem {
                out.append(
                    Finding(
                        area: .provider, status: .warning,
                        title: t.tr("AWS 凭证上次刷新失败", "AWS credentials: the last refresh failed"),
                        detail: failed.message(language: t.language), fix: failed.fixCommand.map(Fix.copyCommand)))
            }
            return out
        case let .failure(error)?:
            let detail = status?.problem.map { $0.message(language: t.language) } ?? error.message
            return [Finding(area: .provider, status: .problem, title: label + kind, detail: detail, fix: fix ?? .openKeyField(.bedrock))]
        case nil:
            return [Finding(area: .provider, status: .ok, title: label)]
        }
    }

    static func permissions(_ facts: Facts, _ t: Words) -> [Finding] {
        var out: [Finding] = []
        switch facts.accessibility {
        case .granted:
            out.append(Finding(area: .permissions, status: .ok, title: t.tr("辅助功能权限已允许", "Accessibility is allowed")))
        case .denied, .notDetermined:
            let named = { text in facts.config?.triggered(text) ?? UIText.triggered(text) },
                without = [
                    t.tr("列表用的键（↓ ↑ → ⏎ Tab Esc）有的 App 也会收到", "some apps can also get the keys a list takes (↓ ↑ → ⏎ Tab Esc)"),
                    t.tr(
                        "多行文字（AI 回答、片段、剪贴板历史）放进终端会变成一行",
                        "text of more than one line (AI answers, snippets, clipboard history) goes into terminals on one line"),
                    t.tr(
                        "剪贴板历史：在图片上按 ⏎ 只会放到剪贴板，要自己按 ⌘V；再按 ⌃V 在多数 App 里不会粘贴",
                        "clipboard history: ⏎ on an image only puts it on the clipboard, for your own ⌘V, and ⌃V again doesn't paste in most apps"
                    ),
                    named(
                        t.tr(
                            "在 Chrome 和 Slack、VS Code 这类 App 里，@ 命令可能读不到选中的文字，⌃V 也可能打不开剪贴板历史",
                            "in Chrome and apps like Slack or VS Code, @ commands may not read the selection, and ⌃V may not open clipboard history"
                        )),
                    t.tr(
                        "有的 App 里（多半是 Chrome 里的网页），列表可能不在光标旁边",
                        "in some apps (often Chrome's pages), a list may show away from the caret"),
                    named(t.tr("@agent 和 @reply 带不上 Chrome 里的网页", "@agent and @reply can't take the Chrome page along")),
                    t.tr("续写的灰字可能超出输入框", "autocomplete's gray text can run past the field's edge"),
                    t.tr("不会从你打的字里学英文词", "English words aren't learned from what you type"),
                    t.tr(
                        "少数密码框认不出来：续写可能把你在里面打的字发给 AllInOneIME Cloud，建议也可能出现在里面",
                        "a few password fields aren't recognized: autocomplete may send what you type in them to AllInOneIME Cloud, and suggestions may show there"
                    ),
                ]
            let detail =
                [t.tr("这些会受影响：", "what doesn't work fully:")] + without.map { "• " + $0 }
                + [
                    t.tr(
                        "如果系统设置 → 隐私与安全性 → 辅助功能里 AllInOneIME 已经打开，先关掉再打开（macOS 可能还留着上一个版本的权限）",
                        "If AllInOneIME is already on in System Settings → Privacy & Security → Accessibility, turn it off and on again (macOS can keep the permission for the previous version)"
                    )
                ]
            out.append(
                Finding(
                    area: .permissions, status: .warning, title: t.tr("辅助功能权限没有允许", "Accessibility isn't allowed"),
                    detail: detail.joined(separator: "\n"), fix: .openPrivacy(.accessibility),
                    summary: t.tr(
                        "没有它，一些功能不能完全正常；系统设置里已经打开的话，先关掉再打开。",
                        "Some features don't fully work without it; if it's already on in System Settings, turn it off and on again.")))
        case .unknown: break
        }
        out += voice(facts, t)
        let denied = facts.automation.filter { $0.value == .denied }.keys.sorted()
        if !denied.isEmpty {
            out.append(
                Finding(
                    area: .permissions, status: .warning,
                    title: t.tr("不能控制：", "Not allowed to control: ") + denied.joined(separator: t.tr("、", ", ")),
                    detail: t.tr("在「自动化」里允许", "allow it under Automation"), fix: .openPrivacy(.automation)))
        }
        let allowed = facts.automation.filter { $0.value == .granted }.keys.sorted()
        if !allowed.isEmpty {
            out.append(
                Finding(
                    area: .permissions, status: .ok,
                    title: t.tr("可以控制：", "Allowed to control: ") + allowed.joined(separator: t.tr("、", ", "))))
        }
        return out
    }

    static func extensions(_ facts: Facts, _ t: Words) -> [Finding] {
        var out: [Finding] = []
        if !facts.skippedExtensions.isEmpty {
            out.append(
                Finding(
                    area: .extensions, status: .warning,
                    title: facts.skippedExtensions.count == 1
                        ? t.tr("1 个扩展命令没有加载", "1 extension command wasn't loaded")
                        : t.tr(
                            "\(facts.skippedExtensions.count) 个扩展命令没有加载",
                            "\(facts.skippedExtensions.count) extension commands weren't loaded"),
                    detail: facts.skippedExtensions.prefix(3).joined(separator: t.tr("；", "; "))))
        }
        if !facts.pluginErrors.isEmpty {
            out.append(
                Finding(
                    area: .extensions, status: .warning, title: t.tr("插件有问题", "Plugin problems"),
                    detail: facts.pluginErrors.prefix(3).joined(separator: t.tr("；", "; "))))
        }
        if out.isEmpty { out.append(Finding(area: .extensions, status: .ok, title: t.tr("扩展和插件都正常", "Extensions and plugins load fine"))) }
        return out
    }

    static func updates(_ facts: Facts, _ t: Words) -> [Finding] {
        let u = facts.updates
        var out: [Finding] = []
        if let available = u.available {
            out.append(
                Finding(
                    area: .updates, status: .warning,
                    title: t.tr(
                        "有新版本 \(available)（现在是 \(u.version)）",
                        "AllInOneIME \(available) is available (you have \(u.version))"),
                    detail: t.tr("可以检查并更新", "check for updates to install it"), fix: .checkForUpdates))
        } else {
            out.append(
                Finding(
                    area: .updates, status: .ok,
                    title: u.checkEnabled
                        ? t.tr("更新：自动检查", "Updates: checked automatically")
                        : t.tr("更新：不自动检查", "Updates: not checked automatically"),
                    detail: t.tr("当前版本 \(u.version)", "you have \(u.version)")))
        }
        if let error = u.lastError {
            out.append(
                Finding(
                    area: .updates, status: .warning, title: t.tr("上次更新没有成功", "The last update didn't work"), detail: error,
                    fix: .checkForUpdates))
        }
        return out
    }

    public static func canTestConnection(_ facts: Facts) -> Bool {
        guard let config = facts.config else { return false }
        return canTestConnection(facts, provider: config.provider)
    }

    static func canTestConnection(_ facts: Facts, provider: Provider) -> Bool {
        switch provider {
        case .apple: return facts.apple == .available
        case .bedrock: if case .success? = facts.awsProfile { return true } else { return false }
        case .anthropic, .gemini, .openai, .hosted: return facts.keySaved[provider] == true
        }
    }

    public static let knownConfigKeys = Set(Config.allKeys + Config.retiredKeys)

    public static func configFindings(data: Data?, error: String?, config: Config?, chinese: Bool) -> [Finding] {
        configFindings(data: data, error: error, config: config, language: InterfaceLanguage.code(chinese: chinese))
    }

    public static func configFindings(data: Data?, error: String?, config: Config?, language: String) -> [Finding] {
        let t = Words(language: language)
        if let error {
            return [
                Finding(
                    area: .config, status: .problem, title: t.tr("config.json 读不了", "config.json can't be read"),
                    detail: error
                        + t.tr(
                            "（打开设置 →「更多设置」→「高级」→ 配置文件修正它；不会自动删除）",
                            " (fix it in the file, Settings → More Settings → Advanced; it's never deleted for you)"))
            ]
        }
        guard let config else { return [] }
        var out: [Finding] = []
        let raw = data.flatMap { try? OutsideJSON.object(with: $0) as? [String: Any] } ?? [:]
        let unknown = Set(raw.keys).subtracting(knownConfigKeys).sorted()
        if !unknown.isEmpty {
            out.append(
                Finding(
                    area: .config, status: .warning,
                    title: t.tr("config.json 里有不认识的键", "config.json has keys this version doesn't know"),
                    detail: unknown.prefix(5).joined(separator: ", ") + t.tr("（会被忽略）", " (ignored)")))
        }
        if config.typeOutRate < TypeOut.slowestRate * 0.999 || config.typeOutRate > TypeOut.fastestRate {
            func number(_ value: Double) -> String { value == value.rounded() ? String(Int(value)) : String(format: "%.2f", value) }
            let (rate, slowest, fastest) = ("\(config.typeOutRate)", number(TypeOut.slowestRate), number(TypeOut.fastestRate))
            out.append(
                Finding(
                    area: .config, status: .problem, title: t.tr("打字速度超出范围", "The typing speed is out of range"),
                    detail: t.tr(
                        "每秒 \(rate) 个字（应在 \(slowest) 到 \(fastest) 之间）",
                        "\(rate) characters a second (should be between \(slowest) and \(fastest))"),
                    fix: .repairConfig([.init(key: .setting(.typeOutRate), value: .number(TypeOut.defaultRate))])))
        }
        if config.maxTokens < 1 || config.timeoutSeconds <= 0 || (config.temperature.map { $0 < 0 || $0 > 2 } ?? false) {
            let mac = Platform.current.terms.device == .mac
            out.append(
                Finding(
                    area: mac ? .provider : .config, status: .problem,
                    title: mac
                        ? t.tr("模型参数超出范围", "A model setting is out of range")
                        : t.tr("高级设置里的值超出范围", "An Advanced setting is out of range"),
                    detail: mac
                        ? t.tr(
                            "在设置 → AI 里恢复默认（最多输出 tokens、超时、temperature）",
                            "restore its default in Settings → AI (output tokens, timeout, temperature)")
                        : t.tr(
                            "在设置 → AI 里改（最多输出 tokens、超时、temperature）",
                            "change it in Settings → AI (output tokens, timeout, temperature)")))
        }
        if config.outputLanguages.count > AIConfig.maxOutputLanguages {
            let kept = config.outputLanguages.prefix(AIConfig.maxOutputLanguages).map { AIConfig.JSONValue.string($0.code) }
            out.append(
                Finding(
                    area: .config, status: .problem,
                    title: t.tr(
                        "翻译语言超过 \(AIConfig.maxOutputLanguages) 种",
                        "More than \(AIConfig.maxOutputLanguages) translation languages"),
                    detail: t.tr("留下前 \(AIConfig.maxOutputLanguages) 种", "keep the first \(AIConfig.maxOutputLanguages)"),
                    fix: .repairConfig([.init(key: .setting(.outputLanguages), value: .array(kept))])))
        }
        func repeats(_ key: String) -> Bool {
            guard let list = raw[key] as? [String] else { return false }
            return Set(list).count < list.count
        }
        if repeats("outputLanguages") || repeats("inputLanguages") {
            out.append(
                Finding(
                    area: .config, status: .warning,
                    title: t.tr("config.json 里有重复的语言", "A language is listed twice in config.json"),
                    detail: t.tr("可以只去掉重复的，别的不动", "the repeats can be removed, nothing else changes"),
                    fix: .resaveConfig))
        }
        if out.isEmpty { out.append(Finding(area: .config, status: .ok, title: t.tr("config.json 正常", "config.json is fine"))) }
        return out
    }

    public static func summarizeLogLines(
        _ lines: [String], home: String = NSHomeDirectory(), limit: Int = 3,
        lunarDatabaseAvailable: Bool = false, openCC: OpenCCNow = .unknown
    ) -> [String] {
        let errors = lines.filter { line in
            let lower = line.lowercased()
            return line.hasPrefix("E") && line.count > 1 && line.dropFirst().first?.isNumber == true
                || lower.contains("error") || lower.contains("failed") || line.hasPrefix("✗")
        }
        var counts: [String: Int] = [:], last: [String: Int] = [:], others = 0
        for (index, line) in errors.enumerated() {
            guard var event = logEvent(line, home: home) else {
                others += 1
                continue
            }
            if lunarDatabaseAvailable, event == missingLunarDatabase { event = providedLunarDatabase }
            if event == failedOpenCC {
                switch openCC {
                case let .provided(since): if let at = glogTime(line), at < since { event = providedOpenCC }
                case .unused: event = unusedOpenCC
                case .unknown: break
                }
            }
            event = event.count > 120 ? String(event.prefix(120)) + "…" : event
            counts[event, default: 0] += 1
            last[event] = index
        }
        var out = last.sorted { $0.value < $1.value }.suffix(limit).map { event, _ in
            let count = counts[event] ?? 1
            return count > 1 ? "\(event), \(count) times" : event
        }
        if others > 0 { out.append(others == 1 ? "1 other log line" : "\(others) other log lines") }
        return out
    }

    static func isOtherLogLines(_ line: String) -> Bool {
        line.range(of: #"^\d+ other log lines?$"#, options: .regularExpression) != nil
    }

    static let missingLunarDatabase = "Rime: a file it needs is missing: lua/lunar.db (the lunar date)"
    static let providedLunarDatabase = "Earlier Rime run: lua/lunar.db was missing; this version provides it"

    static func isResolvedLogEvent(_ line: String) -> Bool {
        [providedLunarDatabase, providedOpenCC, unusedOpenCC].contains { line.hasPrefix($0) }
    }

    static let failedOpenCC = "Rime: the data for Traditional characters (OpenCC) is missing or can't be read"
    static let providedOpenCC = "Earlier Rime run: the data for Traditional characters (OpenCC) couldn't be used; this version provides it"
    static let unusedOpenCC = "Earlier Rime run: the data for Traditional characters (OpenCC) couldn't be used; Simplified is chosen now"

    public enum OpenCCNow: Sendable {
        case unknown
        case provided(since: Date)
        case unused
    }

    static func glogTime(_ line: String, timeZone: TimeZone = .current) -> Date? {
        guard let range = line.range(of: #"^[IWEF]\d{8} \d{2}:\d{2}:\d{2}(\.\d+)?"#, options: .regularExpression) else { return nil }
        let stamp = line[range].dropFirst()
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.timeZone = timeZone
        formatter.dateFormat = "yyyyMMdd HH:mm:ss"
        guard let seconds = formatter.date(from: String(stamp.prefix(17))) else { return nil }
        return seconds.addingTimeInterval(Double("0" + stamp.dropFirst(17)) ?? 0)
    }

    static func localizedLogEvent(_ line: String, _ t: Words) -> String {
        var event = line, count: Int?
        if let range = line.range(of: #", \d+ times$"#, options: .regularExpression) {
            count = Int(line[range].filter(\.isNumber))
            event = String(line[..<range.lowerBound])
        }
        switch event {
        case missingLunarDatabase:
            event = t.tr("Rime：缺少所需文件 lua/lunar.db（农历日期）", "Rime: a file it needs is missing: lua/lunar.db (the lunar date)")
        case providedLunarDatabase:
            event = t.tr("之前运行 Rime 时缺少 lua/lunar.db；此版本已提供该文件", "Earlier Rime run: lua/lunar.db was missing; this version provides it")
        case failedOpenCC:
            event = t.tr(
                "Rime：繁体字的转换数据（OpenCC）缺少或读不出来；请重新安装 AllInOneIME（先删掉你自己放进 Rime 用户目录 opencc 文件夹里的文件），或在设置 →「常用」→「字形」里选「简体」",
                "Rime: the data for Traditional characters (OpenCC) is missing or can't be read; reinstall AllInOneIME (first remove any files of your own from the Rime folder's opencc), or choose Simplified under Settings → Common → Characters"
            )
        case providedOpenCC:
            event = t.tr(
                "之前运行 Rime 时用不了繁体字的转换数据（OpenCC）；此版本已提供",
                "Earlier Rime run: the data for Traditional characters (OpenCC) couldn't be used; this version provides it")
        case unusedOpenCC:
            event = t.tr(
                "之前运行 Rime 时用不了繁体字的转换数据（OpenCC）；现在选的是简体",
                "Earlier Rime run: the data for Traditional characters (OpenCC) couldn't be used; Simplified is chosen now")
        default: break
        }
        return event + (count.map { t.tr("，\($0) 次", ", \($0) times") } ?? "")
    }

    static func logEvent(_ line: String, home: String) -> String? {
        var text = line
        for (open, close) in quotes {
            text = text.replacingOccurrences(
                of: NSRegularExpression.escapedPattern(for: open) + "[^" + close + "]*"
                    + NSRegularExpression.escapedPattern(for: close),
                with: " ", options: .regularExpression)
        }
        if !home.isEmpty { text = text.replacingOccurrences(of: home, with: "~") }
        let reason = logReason(text).map { " (\($0))" } ?? ""
        if let glog = text.range(of: #"^E\d{8} [^\]]*\] "#, options: .regularExpression) {
            let source = text[glog].range(of: #"[A-Za-z_]+(?=\.(cc|cpp|h):\d+\])"#, options: .regularExpression)
                .map { String(text[glog][$0]) }
            let message = text[glog.upperBound...].lowercased()
            if source == "mapped_file" || source == "reverse_lookup_dictionary",
                line.contains("lua/lunar.db") || line.contains(#"lua\lunar.db"#),
                line.contains("non-existent file") || line.contains("Error opening reversedb")
            {
                return missingLunarDatabase
            }
            if message.contains("opencc config not found") || message.contains("error initializing opencc") { return failedOpenCC }
            if message.contains("lookup") { return "Rime lookup failed" + reason }
            if message.contains("deploy") || source == "deployer" || source == "deployment_tasks" {
                return "Rime deployment failed" + reason
            }
            let dictionary =
                ["dict", "table", "prism", "schema", ".yaml", ".bin"].contains { message.contains($0) }
                || ["dictionary", "table", "prism", "schema", "config"].contains(source ?? "")
            if message.contains("load"), dictionary {
                let path = String(text[glog.upperBound...]).split(whereSeparator: \.isWhitespace).first { $0.hasPrefix("~/") }
                return "Rime dictionary failed to load" + (path.map { ": " + $0 } ?? reason)
            }
            let components: Set<String> = ["engine", "dictionary", "deployer", "schema", "switcher", "table", "prism", "user_db", "levers"]
            return "error in Rime" + (source.map { components.contains($0) ? " (\($0))" : "" } ?? "")
        }
        let lower = text.lowercased()
        func has(_ words: String...) -> Bool { words.contains { lower.contains($0) } }
        if has("update check") { return "update check failed" + reason }
        if has("rolling back") || lower.hasPrefix("✗") || has("update") && has("install", "move", "stag", "helper", "register", "swap") {
            return "update failed to install" + reason
        }
        if has("download") { return (has("pack") ? "language pack download failed" : "download failed") + reason }
        if has("plugin") {
            let name = text.range(of: #"(?i)plugin[ :]+([a-z0-9][a-z0-9._-]{0,31})\b"#, options: .regularExpression)
                .flatMap { range -> String? in
                    let word = text[range].split(whereSeparator: { $0 == " " || $0 == ":" }).last.map(String.init)
                    return word.flatMap { ["failed", "error", "can't", "couldn't", "is", "was"].contains($0.lowercased()) ? nil : $0 }
                }
            return (name.map { "plugin \($0) failed to load" } ?? "a plugin failed to load") + reason
        }
        if has("extension", "script") { return "an extension failed to run" + reason }
        if has("keychain") { return "keychain access failed" + reason }
        if has("config.json", "config file") { return "config.json couldn't be read" + reason }
        if has("bedrock", "anthropic", "gemini", "openai", "provider", "request") { return "AI request failed" + reason }
        return nil
    }

    static func logReason(_ text: String) -> String? {
        let lower = text.lowercased()
        func code(_ pattern: String) -> String? { text.range(of: pattern, options: .regularExpression).map { String(text[$0]) } }
        let urlCode = code(#"-10(0[0-9]|1[0-9]|20)\b"#)
        if lower.contains("timed out") || lower.contains("timeout") || urlCode == "-1001" { return "timed out" }
        if lower.contains("offline") || lower.contains("not connected") || lower.contains("network") || lower.contains("could not connect")
            || lower.contains("cannot find host") || urlCode != nil || lower.contains("nsurlerrordomain")
        {
            return "network" + (urlCode.map { ", \($0)" } ?? "")
        }
        if lower.contains("signature") { return "signature" }
        if lower.contains("checksum") || lower.contains("sha256") || lower.contains("mismatch") { return "checksum" }
        if lower.contains("permission") || lower.contains("denied") || lower.contains("not permitted") || text.contains("EACCES") {
            return "permission"
        }
        if lower.contains("no space") || lower.contains("disk full") || text.contains("ENOSPC") { return "disk full" }
        if lower.contains("not found") || lower.contains("no such file") || text.contains("ENOENT") { return "not found" }
        if lower.contains("http") || lower.contains("status"), let status = code(#"\b[1-5][0-9][0-9]\b"#) { return "HTTP \(status)" }
        if let name = code(#"\b[A-Z][A-Za-z]*(Exception|ErrorDomain)\b"#) {
            return name + (code(#"(?<=\s)-?\d{1,6}\b"#).map { " \($0)" } ?? "")
        }
        if let constant = code(#"\bE[A-Z]{3,}\b"#) { return constant }
        return nil
    }

    static let quotes: [(String, String)] = [("\"", "\""), ("“", "”"), ("‘", "’"), ("「", "」"), ("『", "』"), ("«", "»"), ("'", "'")]

    public static func scrub(_ text: String, home: String = NSHomeDirectory()) -> String {
        let homeless = home.isEmpty ? text : text.replacingOccurrences(of: home, with: "~")
        return AIConfig.maskingKeys(maskingAbsolutePaths(homeless), with: "[KEY]")
    }

    static func maskingAbsolutePaths(_ text: String) -> String {
        var out = text
        for (regex, keepsScheme) in [(fileURLPath, true), (absolutePath, false)] {
            let ns = out as NSString
            let masked = NSMutableString(string: out)
            for match in regex.matches(in: out, range: NSRange(location: 0, length: ns.length)).reversed() {
                let found = ns.substring(with: match.range)
                let scheme = keepsScheme ? ns.substring(with: match.range(at: 1)) : ""
                let lastComponent = found.split(separator: "/").last.map(String.init) ?? ""
                masked.replaceCharacters(in: match.range, with: scheme + "…/" + (lastComponent.removingPercentEncoding ?? lastComponent))
            }
            out = masked as String
        }
        return out
    }

    private static let pathFolder = #"[^/\n:"“”'‘’「」]*[^/\s:"“”'‘’「」]"#
    private static let pathLast = #"[^/\s:"“”'‘’「」,;()]+(?:[ \t](?![a-z])[^/\s:"“”'‘’「」,;()]+)*"#
    private static let fileURLPath = try! NSRegularExpression(pattern: #"(?i)(file://)(?:localhost)?/(?:\#(pathFolder)/)*\#(pathLast)"#)
    private static let absolutePath = try! NSRegularExpression(pattern: #"(?<![\w~./:\\…-])/(?:\#(pathFolder)/)*\#(pathLast)"#)

    public static func removeRepeatedLanguages(at url: URL) throws {
        try AIConfig.patchingFile(at: url) { file in
            for key in ["outputLanguages", "inputLanguages"] {
                guard case let .array(items)? = file[key] else { continue }
                var seen: [AIConfig.JSONValue] = []
                for item in items where !seen.contains(item) { seen.append(item) }
                file[key] = .array(seen)
            }
        }
    }

    public static func report(_ findings: [Finding], areas: Set<Area>? = nil) -> String {
        findings.enumerated().compactMap { index, finding in
            guard areas?.contains(finding.area) ?? true else { return nil }
            let id = finding.fix == nil ? "" : " [fix F\(index + 1)]"
            let text = scrub(finding.text(chinese: false)).split(whereSeparator: \.isNewline).joined(separator: " ")
            return "- \(finding.area.rawValue): \(text)\(id)"
        }.joined(separator: "\n")
    }

    public static func summary(_ findings: [Finding], language: String) -> String {
        let t = Words(language: language)
        let problems = findings.filter { $0.status == .problem }.count, warnings = findings.filter { $0.status == .warning }.count
        let fine = findings.count - problems - warnings
        if problems == 0, warnings == 0 { return t.tr("全部正常（\(fine) 项）", "All \(fine) checks are fine") }
        let problemCount = problems == 1 ? t.tr("1 个问题", "1 problem") : t.tr("\(problems) 个问题", "\(problems) problems")
        let warningCount = warnings == 1 ? t.tr("1 个提醒", "1 warning") : t.tr("\(warnings) 个提醒", "\(warnings) warnings")
        let fineCount = t.tr("\(fine) 项正常", "\(fine) fine")
        if problems == 0 { return t.tr("\(warningCount)，\(fineCount)", "\(warningCount), \(fineCount)") }
        if warnings == 0 { return t.tr("\(problemCount)，\(fineCount)", "\(problemCount), \(fineCount)") }
        return t.tr("\(problemCount)，\(warningCount)，\(fineCount)", "\(problemCount), \(warningCount), \(fineCount)")
    }

    public static func summary(_ findings: [Finding], chinese: Bool) -> String {
        summary(findings, language: InterfaceLanguage.code(chinese: chinese))
    }

    typealias Words = InterfaceWords
}

extension InterfaceWords {
    func appleReason(_ availability: AppleModelAvailability) -> String {
        switch availability {
        case .available: return tr("可以用", "ready")
        case .unsupportedSystem: return tr("需要 macOS 26", "needs macOS 26")
        case .deviceNotEligible: return tr("这台 Mac 不支持", "not supported on this Mac")
        case .appleIntelligenceNotEnabled:
            return tr(
                "在系统设置 → Apple 智能与 Siri 里打开",
                "turn it on in System Settings → Apple Intelligence & Siri")
        case .modelNotReady: return tr("模型还没准备好（可能还在下载）", "the model isn't ready yet (it may still be downloading)")
        }
    }
}

extension Doctor {
    public static func fixPreview(_ fixes: [Fix], config: Config, environment env: AIConfig.Environment) -> AIConfig.Preview? {
        let t = Words(language: env.language)
        var rows: [AIConfig.Row] = []
        var working = config
        for fix in fixes {
            func action(_ label: String, _ action: AIConfig.Action) {
                rows.append(AIConfig.Row(key: "doctor", label: label, status: .action, action: action))
            }
            switch fix {
            case let .repairConfig(changes):
                let checked = AIConfig.check(AIConfig.Proposal(changes: changes), config: working, environment: env).rows
                    .filter { !$0.isRefused }
                AIConfig.apply(checked.compactMap(\.edit), to: &working)
                rows += checked
            case .resaveConfig:
                action(
                    t.tr(
                        "去掉 config.json 里重复的语言（别的不动）",
                        "Remove the repeated languages from config.json (nothing else changes)"), .resaveConfig)
            case .enableInputMethod: action(t.tr("重新启用 AllInOneIME 输入法", "Enable the AllInOneIME input method again"), .enableInputMethod)
            case let .openPrivacy(pane): action(pane.label(t), .openPrivacy(pane))
            case let .downloadPack(language):
                action(
                    t.tr("下载\(language.displayName)语言包", "Download the \(language.name(in: t.language)) language pack"),
                    .downloadPack(language))
            case .openAppleIntelligenceSettings:
                action(t.tr("打开系统设置 → Apple 智能与 Siri", "Open System Settings → Apple Intelligence & Siri"), .openAppleIntelligenceSettings)
            case .turnOnAutocomplete:
                rows += [AIConfig.checkAutocomplete(.bool(true), in: working, text: AIConfig.Text(language: env.language))].compactMap {
                    $0
                }
            case .checkForUpdates: action(t.tr("检查更新", "Check for updates"), .checkForUpdates)
            case let .copyCommand(command):
                action(t.tr("复制命令到剪贴板，在终端里运行：\(command)", "Copy the command to run in Terminal: \(command)"), .copyCommand(command))
            case let .openKeyField(provider):
                let text = AIConfig.Text(language: env.language)
                rows.append(
                    provider == .bedrock
                        ? AIConfig.Row(
                            key: "\(provider.rawValue).apiKey", label: text.keyLabel(provider),
                            new: Platform.current.terms.device == .mac
                                ? t.tr("在设置 → AI 里看 AWS profile", "check the AWS profile in Settings → AI")
                                : t.tr("在设置 → AI 服务里看 AWS profile", "check the AWS profile in Settings → AI Provider"),
                            status: .needsKey(provider))
                        : AIConfig.Row(
                            key: "\(provider.rawValue).apiKey", label: text.needsKey(provider),
                            new: text.addKey(provider, choose: false), status: .needsKey(provider)))
            }
        }
        let preview = AIConfig.Preview(rows: rows)
        return preview.canApply ? preview : nil
    }
}

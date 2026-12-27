import Foundation

extension Config {
    public func suggestionsSettings(refreshes: [CompletionSourceRefresh] = []) -> SuggestionsSettings {
        SuggestionsSettings(
            master: suggestions, apps: appProfiles.compactMapValues(\.suggestions), enabled: completionSources,
            refreshes: refreshes, commands: customCommands.filter { $0.type == .suggestions && !awaitsConfirmation($0) },
            insert: suggestionsInsert, appInserts: appProfiles.compactMapValues(\.suggestionsInsert),
            off: completionSourcesOff)
    }

    public func turnedOff(_ key: CompletionSourceKey) -> Bool { completionSourcesOff.contains(key) }

    mutating func setTurnedOff(_ key: CompletionSourceKey, _ off: Bool) {
        completionSourcesOff.removeAll { $0 == key }
        if off { completionSourcesOff.append(key) }
    }

    public func approval(of source: CompletionSource, in plugin: InstalledPlugin) -> CompletionSourceApproval? {
        completionSources.first { $0.plugin == plugin.name && $0.source == source.name }
    }

    public mutating func setCompletionSource(_ source: CompletionSource, of plugin: InstalledPlugin, enabled: Bool) {
        completionSources.removeAll { $0.plugin == plugin.name && $0.source == source.name }
        setTurnedOff(CompletionSourceKey(plugin: plugin.name, source: source.name), !enabled)
        if enabled, let approval = CompletionSourceApproval(enabling: source, of: plugin) { completionSources.append(approval) }
    }

    public func hasNewPlugins(_ plugins: [InstalledPlugin]) -> Bool {
        plugins.contains { !pluginsSeen.contains($0.name) }
    }

    @discardableResult
    public mutating func approveNewPlugins(_ plugins: [InstalledPlugin]) -> Bool {
        var changed = false
        for plugin in plugins where !pluginsSeen.contains(plugin.name) {
            for source in plugin.manifest.completions {
                guard approval(of: source, in: plugin) == nil, !turnedOff(CompletionSourceKey(plugin: plugin.name, source: source.name)),
                    let approval = CompletionSourceApproval(enabling: source, of: plugin)
                else { continue }
                completionSources.append(approval)
            }
            pluginsSeen.append(plugin.name)
            changed = true
        }
        return changed
    }

    @discardableResult
    public mutating func forgetPlugin(_ name: String) -> Bool {
        let before = (completionSources.count, pluginsSeen.count)
        completionSources.removeAll { $0.plugin == name }
        pluginsSeen.removeAll { $0 == name }
        return before != (completionSources.count, pluginsSeen.count)
    }

    @discardableResult
    public mutating func markLapsed(_ lapsed: [CompletionSourceApproval]) -> Bool {
        var changed = false
        for index in completionSources.indices where !completionSources[index].lapsed && lapsed.contains(completionSources[index]) {
            completionSources[index].lapsed = true
            changed = true
        }
        return changed
    }
}

extension SuggestionsSettings {
    public var sourceKeys: Set<CompletionSourceKey> {
        Set(
            enabled.map { CompletionSourceKey(plugin: $0.plugin, source: $0.source) }
                + commands.map { CompletionSourceKey(command: $0.name) })
    }

    public func sourceKeys(extensions commands: [ScriptCommand]) -> Set<CompletionSourceKey> {
        sourceKeys.union(
            commands.compactMap { command in
                guard case .success? = command.completion else { return nil }
                let key = CompletionSourceKey(extension: command)
                return off.contains(key) ? nil : key
            })
    }
}

extension CompletionSourceApproval {
    public init?(enabling source: CompletionSource, of plugin: InstalledPlugin) {
        guard let script = plugin.scriptURL, let sha = PluginStore.sha256(of: script) else { return nil }
        self.init(
            plugin: plugin.name, source: source.name, hosts: plugin.manifest.hosts, query: source.query, scriptSHA256: sha,
            terms: Terms(source))
    }

    public func holds(for source: CompletionSource, of plugin: InstalledPlugin) -> Bool {
        guard let script = plugin.scriptURL, let sha = PluginStore.sha256(of: script) else { return false }
        return holds(for: source, hosts: plugin.manifest.hosts, scriptSHA256: sha)
    }

    public static func lapsed(
        _ enabled: [CompletionSourceApproval], plugins: [InstalledPlugin],
        sha256: (URL) -> String? = PluginStore.sha256(of:)
    ) -> [CompletionSourceApproval] {
        enabled.filter { approval in
            guard !approval.lapsed, let plugin = plugins.first(where: { $0.name == approval.plugin }),
                let source = plugin.manifest.completions.first(where: { $0.name == approval.source }),
                let sha = plugin.scriptURL.flatMap(sha256)
            else { return false }
            return !approval.holds(for: source, hosts: plugin.manifest.hosts, scriptSHA256: sha)
        }
    }

    func holds(for source: CompletionSource, hosts: [String], scriptSHA256 sha: String) -> Bool {
        !lapsed && self.source == source.name && query == source.query && scriptSHA256 == sha
            && Set(self.hosts.map { $0.lowercased() }) == Set(hosts.map { $0.lowercased() })
            && terms == Terms(source)
    }
}

extension PluginPreference {
    public static func keychainAccount(plugin: String, name: String) -> String { "plugin.\(plugin).\(name)" }

    public static func stored(for plugin: InstalledPlugin, texts: [String: String]) -> [String: String] {
        var values = texts
        for preference in plugin.manifest.preferences where preference.kind == .password {
            values[preference.name] = APIKeys.keychainKey(account: keychainAccount(plugin: plugin.name, name: preference.name))
        }
        return values
    }

    public static func values(for plugin: InstalledPlugin, set: [String: String]) -> [String: String] {
        var values: [String: String] = [:]
        for preference in plugin.manifest.preferences {
            if let value = set[preference.name], !value.isEmpty {
                values[preference.name] = value
            } else if let value = preference.defaultValue {
                values[preference.name] = value
            }
        }
        return values
    }
}

extension CompletionSource {
    public func summary(hosts: [String], in t: InterfaceWords = InterfaceWords(language: UIText.language)) -> String {
        let after = prefix ?? ""
        let start = prefix.map { t.tr("在 \($0) 后面", "after \($0)") } ?? t.tr("打完整个号码后", "once the whole number is typed")
        var parts: [String] = []
        if list {
            let every = Self.interval(refresh, in: t)
            parts.append(
                t.tr(
                    "\(start)显示插件列表里的行（每 \(every)更新一次，只在你用到时）",
                    "Rows \(start) from the plugin's list (refreshed every \(every), while you use it)"))
        }
        if query {
            let places = hosts.isEmpty ? t.tr("插件", "the plugin") : hosts.joined(separator: ", ")
            parts.append(
                after.isEmpty
                    ? t.tr("会把你打的号码发给 \(places)", "sends what you type to \(places)")
                    : t.tr("会把你在 \(after) 后面打的字发给 \(places)", "sends what you type after \(after) to \(places)"))
        }
        if parts.isEmpty { parts.append(t.tr("\(start)显示插件的行", "Rows \(start) from the plugin")) }
        return parts.joined(separator: t.tr("；", "; "))
    }

    public static func interval(_ seconds: TimeInterval, in t: InterfaceWords = InterfaceWords(language: UIText.language)) -> String {
        let whole = Int(clamping: seconds, rounding: .towardZero)
        if whole % 86400 == 0 { return t.tr("\(whole / 86400) 天", "\(whole / 86400) d") }
        if whole % 3600 == 0 { return t.tr("\(whole / 3600) 小时", "\(whole / 3600) h") }
        return t.tr("\(max(whole / 60, 1)) 分钟", "\(max(whole / 60, 1)) min")
    }
}

extension CompletionSourceStatus {
    public func summary(now: Date = Date(), in t: InterfaceWords = InterfaceWords(language: UIText.language)) -> String? {
        var parts: [String] = []
        if let refreshed {
            parts.append(t.tr("\(items) 项", "\(items) items"))
            parts.append(t.tr("更新于 ", "refreshed ") + RelativeTime.ago(refreshed, now: now, language: t.language, style: .short))
        }
        if paused {
            parts.append(t.tr("已暂停（连续失败）：", "Paused (failed in a row): ") + (error ?? ""))
        } else if let error {
            parts.append(t.tr("上次出错：", "Last error: ") + error)
        }
        return parts.isEmpty ? nil : parts.joined(separator: " · ")
    }
}

extension CustomCommand {
    public func suggestionsState(
        _ config: Config, status: CompletionSourceStatus?, now: Date = Date(),
        in t: InterfaceWords = InterfaceWords(language: UIText.language)
    ) -> (text: String, problem: Bool)? {
        guard let read = suggestionSource else { return nil }
        if config.awaitsConfirmation(self) {
            return (UIText.fromAnotherMac(self, in: t) + t.tr("。", ". ") + UIText.runsNothingUntilAllowed(in: t), true)
        }
        switch read {
        case .failure:
            return (suggestionProblem(trigger: "").map(UIText.describe) ?? t.tr("不能作为建议来源", "Can't be a suggestion source"), true)
        case let .success(source):
            if let reason = source.inactiveReason(config) { return (reason, true) }
            if config.suggestions == false {
                return (
                    t.tr(
                        "建议关着，这个来源不会出现：在「命令」→「脚本、来源和建议」里打开。",
                        "Suggestions are off, so this source doesn't show: turn them on in Commands → Scripts, Sources and Suggestions."), true
                )
            }
            if let summary = status?.summary(now: now, in: t) { return (summary, status?.error != nil) }
            return (t.tr("还没加载过：下次有输入框获得焦点时加载。", "Not loaded yet: it loads when a text field next gets the focus."), false)
        }
    }
}

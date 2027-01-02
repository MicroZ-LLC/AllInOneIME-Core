import Foundation

extension SettingsSchema {
    static let sourcesField = "extensions.sources", sourceDraftField = "extensions.source"

    static func sourceField(_ kind: String, _ url: String) -> String {
        "extensions.source.\(kind).\(PluginLibrary.sha256(Data(url.utf8)).prefix(16))"
    }

    enum SourceAction {
        static let check = "source.check", update = "source.update", review = "source.review", enable = "source.enable"
        static let reclone = "source.reclone", pin = "source.pin", reveal = "source.reveal", choose = "source.choose"
        static let dismiss = "dismiss"
    }

    mutating func sourceFields() -> [Field] {
        guard let sources else { return [] }
        var fields: [Field] = []
        let statuses = config.extensionSources.isEmpty ? [:] : sources.statuses()
        let help = tr(
            "来源是一个 Git 仓库里的扩展包：用你自己的 git 和 SSH 设置克隆，检查之后才启用。每天检查一次新提交，由你点「更新」。",
            "A source is an extension bundle in a Git repository: cloned with your own git and SSH setup, and enabled only after you've reviewed it. New commits show here once a day; nothing updates until you press Update."
        )
        var list = Field(id: Self.sourcesField, kind: .items, label: tr("扩展来源", "Extension Sources"), help: help)
        (list.actions, list.schema) = ([SettingsAction.add], Self.sourceForm)
        let updates = sources.updateCount(config)
        (list.value, list.text) = (.number(Double(updates)), updates > 0 ? SourceText.updates(updates) : nil)
        list.status = sources.trouble.map(SourceText.describe)
        var items: [SettingsDocument.Item] = []
        for source in config.extensionSources { items.append(item(source, statuses[source.url], sources)) }
        list.items = items
        add(list, to: &fields)
        let store = store
        handlers[list.id] = { action in Self.perform(action, sources, store) }
        draftField(&fields, sources)
        return fields
    }

    private static var sourceForm: [Field] {
        func line(_ id: String, _ label: String, _ placeholder: String) -> Field {
            var field = Field(id: id, kind: .text, label: label)
            (field.placeholder, field.optional) = (placeholder, id == "url" ? nil : true)
            return field
        }
        return [
            line("url", tr("Git 地址", "Git address"), "git@github.com:you/my-extensions.git"),
            line("branch", tr("分支", "Branch"), tr("默认分支", "the default branch")),
            line("path", tr("扩展包所在文件夹", "Bundle folder"), tr("自动查找 extension.json", "found by its extension.json")),
            line("pin", tr("固定到标签或提交", "Pin to a tag or commit"), tr("不固定：跟随分支", "none: follow the branch")),
        ]
    }

    private static func perform(_ action: SettingsAction, _ sources: SourceSettings, _ store: SettingsStore)
        -> Result<SettingsActionOutcome, SettingsProblem>
    {
        func failed(_ message: String) -> Result<SettingsActionOutcome, SettingsProblem> {
            .failure(SettingsProblem(.failed, field: action.field, message: message))
        }
        if action.name == SettingsAction.add {
            guard case let .object(typed)? = action.value, let source = source(from: typed) else { return failed(SettingsService.badValue) }
            if let problem = problem(with: source, in: store.config) { return failed(SourceText.describe(problem)) }
            sources.review(source)
            return .success(SettingsActionOutcome())
        }
        guard let source = store.config.extensionSources.first(where: { $0.url == action.item }) else {
            return failed(SourceText.describe(ExtensionSourceError.notAdded))
        }
        guard !sources.isBusy(source) else { return failed(SourceText.busy) }
        switch action.name {
        case SourceAction.check: sources.check(source)
        case SourceAction.update: sources.update(source)
        case SourceAction.review, SourceAction.reclone: sources.review(source)
        case SourceAction.pin: sources.pin(source, to: sources.statuses()[source.url]?.commit.map { String($0.prefix(12)) })
        case SourceAction.reveal:
            return sources.reveal(ExtensionSources.bundleFolder(for: source, root: sources.root)).map(failed)
                ?? .success(SettingsActionOutcome())
        case SourceAction.enable, SettingsAction.delete:
            if action.name == SourceAction.enable {
                ExtensionSources.enable(source, in: &store.config, root: sources.root)
            } else {
                ExtensionSources.remove(source, from: &store.config, root: sources.root)
            }
            store.save()
            if let error = store.saveError { return failed(error) }
            if action.name == SettingsAction.delete { sources.forget(source) }
        default: return .failure(SettingsProblem(.notChangeable, field: action.field, message: SettingsService.notChangeable))
        }
        return .success(SettingsActionOutcome())
    }

    private static func source(from value: [String: JSON]) -> ExtensionSource? {
        func text(_ key: String) -> String? {
            value[key]?.string.map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }.flatMap { $0.isEmpty ? nil : $0 }
        }
        return text("url").map { ExtensionSource(url: $0, path: text("path"), branch: text("branch"), pin: text("pin")) }
    }

    private static func problem(with source: ExtensionSource, in config: Config) -> (any Error)? {
        do {
            _ = try ExtensionSources.validate(source.url)
            try ExtensionSources.checkFolder(for: source.url, in: config)
        } catch { return error }
        return config.extensionSources.contains { $0.url == source.url } ? ExtensionSourceError.alreadyAdded : nil
    }

    private mutating func item(_ source: ExtensionSource, _ status: ExtensionSourceStatus?, _ sources: SourceSettings)
        -> SettingsDocument.Item
    {
        let trusted = ExtensionSources.isTrusted(source, status)
        let enabled = ExtensionSources.isEnabled(source, in: config, root: sources.root), busy = sources.isBusy(source)
        let folder = ExtensionSources.comparable(ExtensionSources.bundleFolder(for: source, root: sources.root).path)
        let bundle = extensions.bundles.first { ExtensionSources.comparable($0.folder.path) == folder }
        var lines = [source.url, SourceText.detail(source, status, trusted: trusted, enabled: enabled)]
        lines.append(loaded(source, folder: folder, trusted: trusted, enabled: enabled, root: sources.root))
        if let status, trusted, source.pin == nil { lines += SourceText.commits(status) }
        if let error = status?.error { lines += [error, SourceText.gitHint(source.url), source.authHint].compactMap { $0 } }
        var actions: [String] = []
        let updates = source.pin == nil ? status?.updates.count ?? 0 : 0
        if !trusted {
            actions = [SourceAction.review]
        } else {
            if !enabled { actions = [SourceAction.enable] }
            if updates > 0, status?.fastForward == true { actions.append(SourceAction.update) }
            if source.pin == nil { actions += [SourceAction.check] + (status?.commit == nil ? [] : [SourceAction.pin]) }
            actions += [SourceAction.reclone, SourceAction.reveal]
        }
        var item = SettingsDocument.Item(
            id: source.url, title: bundle?.title ?? source.repositoryName, detail: lines.joined(separator: "\n"),
            actions: busy ? [] : actions + [SettingsAction.delete])
        let firsts = [SourceAction.review, SourceAction.enable, SourceAction.update, SourceAction.reclone]
        let first = firsts.first { actions.contains($0) && ($0 != SourceAction.reclone || updates > 0) }
        item.value = .object([
            "updates": .number(Double(trusted ? updates : 0)), "first": first.map { .string($0) } ?? .null, "busy": .bool(busy),
        ])
        if trusted { item.fields = switches(source, sources) }
        return item
    }

    private mutating func switches(_ source: ExtensionSource, _ sources: SourceSettings) -> [Field] {
        var fields: [Field] = []
        let (store, url, root, commands, digests) = (store, source.url, sources.root, extensions.commands, sha256)
        func change(_ body: (inout ExtensionSource) -> Void) {
            guard let index = store.config.extensionSources.firstIndex(where: { $0.url == url }) else { return }
            body(&store.config.extensionSources[index])
        }
        let trust = tr(
            "更新以后，它的扩展给的建议照常运行；只对你信任的来源打开，比如你团队的仓库。",
            "Its extensions' suggestions keep running after its updates; turn on only for a source you trust, such as your team's repository."
        )
        add(toggle(Self.sourceField("trust", url), tr("信任它的更新", "Trust its updates"), trust, source.trustUpdates), to: &fields) {
            store.config.setTrustUpdates(Self.bool($0), of: url, extensions: commands, root: root, sha256: digests)
        }
        if source.pin == nil {
            add(
                toggle(Self.sourceField("autoCheck", url), tr("自动检查更新", "Check for Updates Automatically"), nil, source.autoCheck),
                to: &fields
            ) {
                value in change { $0.autoCheck = Self.bool(value) }
            }
        }
        let pinned = tr("固定后停在这个版本，不再检查更新。", "It stays at that version and isn't checked for updates.")
        let pin = text(
            Self.sourceField("pin", url), tr("固定到标签或提交", "Pin to a tag or commit"), pinned, value: source.pin,
            placeholder: tr("不固定：跟随分支", "none: follow the branch"))
        add(pin, to: &fields) { value in
            let typed = value.string?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
            sources.pin(source, to: typed.isEmpty ? nil : typed)
        }
        return fields
    }

    private func loaded(_ source: ExtensionSource, folder: String, trusted: Bool, enabled: Bool, root: URL) -> String {
        if !trusted { return tr("没有加载：还没检查过", "Nothing loaded: not reviewed yet") }
        if !enabled { return tr("没有加载：不在加载列表里", "Nothing loaded: not in the load list") }
        let names = loadedNames(folder)
        if !names.isEmpty { return tr("已加载：", "Loaded: ") + names.joined(separator: " ") }
        let nothing = tr("没有加载：", "Nothing loaded: ")
        if ExtensionSources.leavesClone(source, root: root) {
            return nothing + SourceText.describe(ExtensionSourceError.outsideClone(source.path ?? ""))
        }
        if !FileManager.default.fileExists(atPath: folder) {
            return tr("没有加载：克隆不在了，请重新克隆", "Nothing loaded: the clone is missing; re-clone it")
        }
        let skipped = extensions.skipped.first { ExtensionSources.comparable($0.file.deletingLastPathComponent().path) == folder }
        if let skipped { return nothing + UIText.describe(skipped.problem, file: skipped.file) }
        return tr("没有加载：扩展包里没有能用的命令", "Nothing loaded: the bundle has no usable commands")
    }

    private func loadedNames(_ folder: String) -> [String] {
        let (on, snippets) = (extensions.enabled(config.disabledExtensions), extensions.enabledSnippets(config.disabledExtensions))
        let plugins = PluginStore.load(from: library.directory).plugins
        let hidden = Set(
            Command.hiddenScripts(on, custom: config.customCommands, plugins: plugins, snippets: snippets, absent: config.absentAddons)
                .map(\.script.id))
        let taken = Set(
            Command.hiddenSnippets(snippets, scripts: on, custom: config.customCommands, plugins: plugins, absent: config.absentAddons)
                .map(\.snippet.id))
        func name(_ name: String, isOn: Bool, isHidden: Bool) -> String {
            let note = isHidden ? tr("（名字被占用，没有加载）", " (name taken, not loaded)") : ""
            return config.commandPrefix + name + (isOn ? note : tr("（已关闭）", " (off)"))
        }
        let commands = extensions.commands.filter { ExtensionSources.comparable($0.extensionDirectory.path) == folder }
        let bundle = extensions.bundles.first { ExtensionSources.comparable($0.folder.path) == folder }?.name
        return commands.map { name($0.name, isOn: on.contains($0), isHidden: hidden.contains($0.id)) }
            + extensions.snippets.filter { $0.bundle == bundle }.map {
                name($0.name, isOn: snippets.contains($0), isHidden: taken.contains($0.id))
            }
    }
}

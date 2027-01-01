import Foundation

extension SettingsSchema {
    mutating func extensionsSection() -> SettingsDocument.Section {
        SettingsDocument.Section(
            id: "extensions", title: tr("脚本扩展", "Script Extensions"),
            footer: triggered(
                tr(
                    "每个脚本是一个 @ 命令，名字取自文件名（convert-timestamp.sh → @converttimestamp），写法见 docs/extensions.md。",
                    "Each script is an @ command named after its file (convert-timestamp.sh → @converttimestamp); see docs/extensions.md."
                )),
            fields: scriptExtensions() + sourceFields())
    }

    mutating func scriptExtensions() -> [Field] {
        var fields: [Field] = []
        let store = store
        var folders = Field(
            id: "extensions.folders", kind: .items, label: tr("文件夹", "Folders"),
            help: tr("选择放脚本或扩展包的文件夹", "Choose a folder of scripts or extension bundles"))
        folders.actions = [SettingsAction.add]
        (folders.textActions, folders.picker) = ([SettingsAction.add], .folder)
        let windows = platform == .windows
        folders.placeholder = windows ? ExtensionStore.windowsShown(ExtensionStore.defaultFolder) : ExtensionStore.defaultFolder
        let listed = ExtensionStore.folders(config, found: ExtensionSourceFolders.shared.found)
        folders.items = listed.map { folder in
            let detail = folder.found ? (folder.hidden ? tr("自动找到 · 已隐藏", "found · hidden") : tr("自动找到", "found")) : tr("添加的", "added")
            let action = folder.found ? (folder.hidden ? SettingsAction.show : SettingsAction.hide) : SettingsAction.remove
            return SettingsDocument.Item(
                id: folder.path, title: windows ? ExtensionStore.windowsShown(folder.path) : folder.path,
                detail: detail, actions: [action])
        }
        add(folders, to: &fields)
        handlers[folders.id] = { action in
            switch action.name {
            case SettingsAction.add:
                let path = action.value?.string?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
                guard !path.isEmpty else {
                    return .failure(SettingsProblem(.badValue, field: action.field, message: SettingsService.badValue))
                }
                store.addExtensionFolder(
                    windows
                        ? ExtensionStore.typedOnWindows(
                            path, home: NSHomeDirectory(),
                            environment: ProcessInfo.processInfo.environment)
                        : ExtensionStore.abbreviated(path))
            case SettingsAction.remove, SettingsAction.hide, SettingsAction.show:
                let listed = ExtensionStore.folders(store.config, found: ExtensionSourceFolders.shared.found)
                let item =
                    windows
                    ? action.item.map {
                        ExtensionStore.typedOnWindows($0, home: NSHomeDirectory(), environment: ProcessInfo.processInfo.environment)
                    } : action.item
                guard
                    let folder = listed.first(where: { $0.path == action.item })
                        ?? listed.first(where: { item != nil && ExtensionStore.isSameFolder($0.path, item!) })
                else {
                    return .failure(SettingsProblem(.badValue, field: action.field, message: SettingsService.badValue))
                }
                store.removeExtensionFolder(folder)
            default:
                return .failure(SettingsProblem(.notChangeable, field: action.field, message: SettingsService.notChangeable))
            }
            return store.saveError.map { .failure(SettingsProblem(.failed, field: action.field, message: $0)) }
                ?? .success(SettingsActionOutcome())
        }

        var list = Field(id: "extensions.installed", kind: .items, label: tr("脚本扩展", "Script Extensions"))
        let index = extensions
        if index.bundles.isEmpty && index.commands.isEmpty {
            list.help = tr(
                "还没有扩展。把脚本、扩展包或 Raycast 的脚本命令放进上面的文件夹就行。",
                "No extensions yet. Put scripts, extension bundles or Raycast Script Commands in a folder above.")
        }
        var items: [SettingsDocument.Item] = []
        for bundle in index.bundles {
            let detail = [bundle.version, bundle.author, bundle.description].compactMap { $0 }.filter { !$0.isEmpty }.joined(
                separator: " · ")
            items.append(
                SettingsDocument.Item(
                    id: "bundle:" + bundle.name, title: bundle.title, detail: detail.isEmpty ? nil : detail,
                    fields: bundleFields(bundle, commands: index.commands.filter { $0.source.bundleName == bundle.name })))
        }
        for command in index.commands where command.source.bundleName == nil {
            var fields: [Field] = []
            add(
                toggle(
                    Self.switchID(command.id), config.commandPrefix + command.name, UIText.summary(command), store.isEnabled(command.id)),
                to: &fields
            ) { store.setEnabled(command.id, Self.bool($0)) }
            fields += extensionCompletionFields(command)
            items.append(
                SettingsDocument.Item(
                    id: command.id, title: config.commandPrefix + command.name,
                    detail: command.source == .raycast ? command.title + " · Raycast" : command.title,
                    fields: fields))
        }
        list.items = items
        add(list, to: &fields)
        return fields
    }

    mutating func bundleFields(_ bundle: ExtensionBundle, commands: [ScriptCommand]) -> [Field] {
        var fields: [Field] = []
        let store = store
        let on = store.isEnabled(bundle.name)
        add(toggle(Self.switchID(bundle.name), bundle.title, bundle.description, on), to: &fields) {
            store.setEnabled(bundle.name, Self.bool($0))
        }
        for preference in bundle.preferences {
            let id = "extensions.preference." + bundle.name + "." + preference.name
            let label = preference.title + (preference.required ? " *" : "")
            let value = store.preference(bundle, preference)
            switch preference.kind {
            case .textfield:
                var text = text(id, label, preference.description, value: value.isEmpty ? nil : value, placeholder: preference.defaultValue)
                text.optional = nil
                add(text, to: &fields) { store.config.extensionPreferences[bundle.name, default: [:]][preference.name] = $0.string ?? "" }
            case .checkbox:
                add(toggle(id, label, preference.description, value == "true"), to: &fields) {
                    store.config.extensionPreferences[bundle.name, default: [:]][preference.name] = Self.bool($0) ? "true" : "false"
                }
            case .dropdown:
                add(
                    choice(
                        id, label, preference.description, value: .string(value),
                        choices: preference.choices.map { (Choice($0.value, $0.title), nil) }), to: &fields
                ) { new in
                    store.config.extensionPreferences[bundle.name, default: [:]][preference.name] = new.string ?? ""
                }
            case .password:
                let account = ExtensionBundle.Preference.keychainAccount(bundle: bundle.name, name: preference.name)
                let saved = APIKeys.hasKeychainKey(account: account)
                add(
                    secret(
                        id, label, preference.description,
                        state: saved ? .saved(ending: APIKeys.keyEnding(account: account)) : .missing,
                        missing: tr("还没有设置", "Not set yet"), removable: saved), to: &fields)
                handlers[id] = { action in
                    if action.name == SettingsAction.setKey, (action.key ?? "").trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                        return .failure(SettingsProblem(.badValue, field: action.field, message: SettingsService.noKey))
                    }
                    let error =
                        action.name == SettingsAction.setKey
                        ? store.setPreference(bundle, preference, action.key ?? "") : store.removePassword(bundle, preference)
                    return error.map { .failure(SettingsProblem(.failed, field: action.field, message: $0)) }
                        ?? .success(SettingsActionOutcome())
                }
            }
        }
        if on {
            for command in commands {
                add(
                    toggle(
                        Self.switchID(command.id), config.commandPrefix + command.name, UIText.summary(command), store.isEnabled(command.id)
                    ),
                    to: &fields
                ) { store.setEnabled(command.id, Self.bool($0)) }
                fields += extensionCompletionFields(command)
            }
        }
        return fields
    }

    mutating func extensionCompletionFields(_ command: ScriptCommand) -> [Field] {
        var fields: [Field] = []
        switch command.completion {
        case nil:
            break
        case let .failure(refused)?:
            var field = Field(id: "extensions.completion.refused." + command.id, kind: .info, label: tr("没有用上的补全", "Completions not used"))
            field.help = refused.reason
            add(field, to: &fields)
        case let .success(source)?:
            let store = store
            let key = CompletionSourceKey(extension: command)
            let (root, sha256) = (extensionSourcesFolder, sha256)
            let state = config.completionState(of: source, in: command, root: root, sha256: sha256)
            let holds = state.on
            var field = toggle("extensions.completion." + command.id, tr("建议", "Suggestions"), source.scriptSummary(), holds)
            if let cantTurnOn = state.cantTurnOn {
                field.status = cantTurnOn
            } else if let reason = source.inactiveReason(config) {
                field.status = reason
            } else if state.changed {
                field.status = CompletionSource.scriptChanged
            } else if holds, config.suggestions == false {
                field.status = tr(
                    "建议关着，这些补全不会出现：在「命令」→「脚本、来源和建议」里打开。",
                    "Suggestions are off, so these completions don't show: turn them on in Commands → Scripts, Sources and Suggestions.")
            } else if holds {
                listState(of: source, key, on: &field)
            }
            let id = field.id
            add(field, to: &fields) { value in
                let on = Self.bool(value)
                if on, let cantTurnOn = state.cantTurnOn { throw SettingsProblem(.badValue, field: id, message: cantTurnOn) }
                store.config.setCompletionSource(source, of: command, enabled: on, root: root, sha256: sha256)
            }
            commandListSwitch("extensions.commandList." + command.id, id: command.id, to: &fields)
        }
        return fields
    }

    static func switchID(_ id: String) -> String { "extensions.on." + id }
}

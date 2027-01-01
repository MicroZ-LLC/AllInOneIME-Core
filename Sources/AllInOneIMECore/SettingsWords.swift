import Foundation

extension OneAt {
    static let systemSettingsID = "com.apple.systempreferences"
    public static let windowsSettingsPath = "ms-settings:"
    static var systemSettingsPath: String {
        Platform.current.terms.device == .mac ? "/System/Applications/System Settings.app" : windowsSettingsPath
    }

    static func isSettingsWord(_ text: String, language: String, started: Bool = false, letters: Int = 3) -> Bool {
        func plain(_ text: String) -> String {
            text.folding(options: [.caseInsensitive, .diacriticInsensitive], locale: nil)
                .split(whereSeparator: \.isWhitespace).joined(separator: " ")
        }
        let t = InterfaceWords(language: language)
        let words = [
            "setting", "settings", "system settings", "设置", "系统设置",
            t.tr("设置", "Settings", key: "oneAt.settingsWord"), t.tr("系统设置", "System Settings"),
        ]
        let typed = plain(text)
        return words.map(plain).contains { $0 == typed || (started && typed.count >= letters && $0.hasPrefix(typed)) }
    }

    static func pinningSettings(_ rows: [Action], _ input: Input) -> [Action] {
        let builtins = input.commands.prefix { $0.custom == nil && $0.plugin == nil && $0.script == nil }
        let ours = builtin(.settings, in: builtins).map(Action.command)
        let started = ours != nil && rows.first == ours
        let typed = [input.text, input.letters].compactMap { $0 }
        guard typed.contains(where: { isSettingsWord($0, language: input.language, started: true, letters: 1) })
        else { return rows }
        let system = systemSettings(in: rows, language: input.language)
        guard typed.contains(where: { isSettingsWord($0, language: input.language, started: started) }) else {
            guard let ours, rows.contains(ours), let place = rows.firstIndex(where: { $0 == ours || $0.isSystemSettings }) else {
                return rows
            }
            var single = rows.filter { $0 != ours && !$0.isSystemSettings }
            single.insert(.open(system), at: place)
            return single
        }
        let others = rows.filter { action in
            guard case let .open(result) = action else { return action != ours }
            return !action.isSystemSettings && result.path != system.path && (ours == nil || result.bundleID != Updater.settingsBundleID)
        }
        return [.open(system)] + [ours].compactMap { $0 } + others
    }

    static func openingSystemSettings(_ rows: [Action], language: String) -> [Action] {
        rows.map { $0 == .command(.settings) ? .open(systemSettings(in: rows, language: language)) : $0 }
    }

    private static func systemSettings(in rows: [Action], language: String) -> SearchResult {
        let found = rows.lazy.compactMap { action -> String? in
            guard case let .open(result) = action, result.bundleID == systemSettingsID else { return nil }
            return result.path
        }.first
        var system = SearchResult(
            name: InterfaceWords(language: language).tr("系统设置", "System Settings"),
            path: found ?? systemSettingsPath, chineseName: "系统设置")
        if Platform.current.terms.device == .mac { system.bundleID = systemSettingsID }
        return system
    }
}

extension Composer {
    func settingsWaitForWords() -> [Effect] {
        if let engine {
            engine.clearComposition()
            engineState = engine.snapshot()
        }
        draft = "\(commandTrigger)\(Command.settings.name) "
        cursorTail = ""
        setLevelOnePhase()
        return [.updateMarkedText, .showPanel]
    }

    func settingsPicked(_ command: Command) -> Effect {
        switch command {
        case .stats: return .openSettingsAt(.weekStats)
        case .lockKeyboard: return .lockKeyboard
        default: return .openSettings
        }
    }

    func settingsMeant(by command: Command) -> Effect {
        command == .settings ? opening(OneAt.systemSettingsPath) : settingsPicked(command)
    }
}

extension OneAt.Action {
    var isSystemSettings: Bool {
        guard case let .open(result) = self else { return false }
        return result.bundleID == OneAt.systemSettingsID || result.path == OneAt.systemSettingsPath
    }
}

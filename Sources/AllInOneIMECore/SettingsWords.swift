import Foundation

extension OneAt {
    static let systemSettingsID = "com.apple.systempreferences"
    static let systemSettingsPath = "/System/Applications/System Settings.app"

    static func isSettingsWord(_ text: String, language: String) -> Bool {
        func plain(_ text: String) -> String {
            text.folding(options: [.caseInsensitive, .diacriticInsensitive], locale: nil)
                .split(whereSeparator: \.isWhitespace).joined(separator: " ")
        }
        let t = InterfaceWords(language: language)
        let words = ["setting", "settings", "system settings", "设置", "系统设置",
                     t.tr("设置", "Settings", key: "oneAt.settingsWord"), t.tr("系统设置", "System Settings")]
        return words.map(plain).contains(plain(text))
    }

    static func pinningSettings(_ rows: [Action], _ input: Input) -> [Action] {
        guard Platform.current.terms.device == .mac,
              [input.text, input.letters].compactMap({ $0 }).contains(where: { isSettingsWord($0, language: input.language) })
        else { return rows }
        let found = rows.lazy.compactMap { action -> String? in
            guard case let .open(result) = action, result.bundleID == systemSettingsID else { return nil }
            return result.path
        }.first
        var system = SearchResult(name: InterfaceWords(language: input.language).tr("系统设置", "System Settings"),
                                  path: found ?? systemSettingsPath, chineseName: "系统设置")
        system.bundleID = systemSettingsID
        let builtins = input.commands.prefix { $0.custom == nil && $0.plugin == nil && $0.script == nil }
        let ours = builtin(.settings, in: builtins).map(Action.command)
        let others = rows.filter { action in
            guard case let .open(result) = action else { return action != ours }
            return !action.isSystemSettings && result.path != system.path
        }
        return [.open(system)] + [ours].compactMap { $0 } + others
    }
}

extension OneAt.Action {
    var isSystemSettings: Bool {
        guard case let .open(result) = self else { return false }
        return result.bundleID == OneAt.systemSettingsID || result.path == OneAt.systemSettingsPath
    }
}

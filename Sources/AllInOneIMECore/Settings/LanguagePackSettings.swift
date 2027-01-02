import Foundation

public struct LanguagePackSettings: Sendable {
    public enum State: Equatable, Sendable {
        case missing
        case downloading(Double)
        case failed(String)
        case off(String)
        case installed
    }

    public struct Installed: Equatable, Sendable {
        public var version: String
        public var bytes: Int64?
        public var source: LanguagePackRecord.Source
        public var needsUpdate: Bool
        public var waitsForRestart: Bool

        public init(
            version: String, bytes: Int64?, source: LanguagePackRecord.Source = .library, needsUpdate: Bool = false,
            waitsForRestart: Bool = false
        ) {
            (self.version, self.bytes, self.source) = (version, bytes, source)
            (self.needsUpdate, self.waitsForRestart) = (needsUpdate, waitsForRestart)
        }
    }

    var state: @Sendable () -> State
    var install: @Sendable () async -> String?
    public var installed: @Sendable () -> Installed? = { nil }
    public var remove: (@Sendable () -> String?)?

    public init(state: @escaping @Sendable () -> State, install: @escaping @Sendable () async -> String?) {
        (self.state, self.install) = (state, install)
    }
}

extension SettingsSchema {
    static let packFields = [(Language.chinese, "chinesePack"), (.korean, "koreanPack"), (.hindi, "hindiPack")]

    mutating func languagePackFields(_ fields: inout [Field]) {
        for (language, id) in Self.packFields where config.inputLanguages.contains(language) {
            guard let pack = LanguagePack.for(language), let settings = languagePacks[language] else { continue }
            downloadField(id, label: Self.label(of: pack), help: Self.help(for: pack), settings).map { fields.append($0) }
            guard let remove = settings.remove else { continue }
            let store = store
            handlers[id] = { action in
                guard action.name == SettingsAction.removePack else {
                    return .failure(SettingsProblem(.notChangeable, field: id, message: SettingsService.notChangeable))
                }
                let before = store.config
                store.removePackLanguage(language)
                guard let failure = store.saved({ _ in }) ?? remove() else { return .success(SettingsActionOutcome()) }
                _ = store.saved { $0 = before }
                return .failure(SettingsProblem(.failed, field: id, message: failure))
            }
        }
    }

    func downloadField(
        _ id: String, label: String, help: String?, removal: String = SettingsAction.removePack, _ settings: LanguagePackSettings
    ) -> Field? {
        var field = Field(id: id, kind: .button, label: label, help: help)
        switch settings.state() {
        case .missing: field.actions = [SettingsAction.install]
        case let .downloading(share):
            (field.actions, field.status) = ([SettingsAction.install], tr("正在下载 \(Int(share * 100))%", "Downloading \(Int(share * 100))%"))
        case let .failed(message): (field.actions, field.status) = ([SettingsAction.install], message)
        case let .off(message): (field.actions, field.status) = ([SettingsAction.retry], message)
        case .installed:
            guard let installed = settings.installed() else { return nil }
            field.status = Self.describe(installed)
            field.actions =
                (installed.needsUpdate ? [SettingsAction.update] : []) + (settings.remove == nil ? [] : [removal])
        }
        return field
    }

    private static func label(of pack: LanguagePack) -> String {
        pack == .chinesePinyin
            ? tr("中文词库", "Chinese dictionary") : tr("\(pack.name.text(chinese: true))语言包", "\(pack.name.en) language pack")
    }

    private static func help(for pack: LanguagePack) -> String? {
        switch pack {
        case .chinesePinyin:
            return tr("打拼音要用的词库（rime-ice，约 34 MB），单独下载。", "What pinyin types from (rime-ice, about 34 MB), downloaded separately.")
        case .koreanHangul:
            return tr(
                "두벌식（两套式）：按键位打字母，自动组成音节，比如 g k s → 한。Shift 打紧音（ㄲ ㄸ ㅃ ㅆ ㅉ）和 ㅒ ㅖ。",
                "Dubeolsik (2-set): keys give jamo, composed into syllables as you type, e.g. g k s → 한. Shift for ㄲ ㄸ ㅃ ㅆ ㅉ and ㅒ ㅖ.")
        case .hindiPhonetic:
            return tr(
                "用拉丁字母按发音打出天城文（namaste → नमस्ते）：空格上屏第一种写法，数字选别的。",
                "Type it as it sounds in Latin letters for Devanagari (namaste → नमस्ते): Space puts in the first spelling, a digit another.")
        default: return nil
        }
    }

    private static func describe(_ installed: LanguagePackSettings.Installed) -> String {
        if installed.waitsForRestart {
            return tr("新版本已经下好，下次启动时换上", "A newer version is here: it's put in at the next start")
        }
        if installed.needsUpdate { return tr("需要更新语言包", "The language pack needs an update") }
        let size = installed.bytes.map { ByteCountFormatter.string(fromByteCount: $0, countStyle: .file) }
        return ([installed.version] + [size].compactMap(\.self)).joined(separator: " · ")
    }
}

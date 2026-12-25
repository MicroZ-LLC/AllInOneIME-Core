import Foundation

public struct LanguagePackSettings: Sendable {
    public enum State: Equatable, Sendable {
        case missing
        case downloading(Double)
        case failed(String)
        case installed
    }

    var state: @Sendable () -> State
    var install: @Sendable () async -> String?

    public init(state: @escaping @Sendable () -> State, install: @escaping @Sendable () async -> String?) {
        (self.state, self.install) = (state, install)
    }
}

extension SettingsSchema {
    static let chinesePackField = "chinesePack"

    func chinesePackFields() -> [Field] {
        guard config.inputLanguages.contains(.chinese), let state = chinesePack?.state(), state != .installed else { return [] }
        var field = Field(id: Self.chinesePackField, kind: .button, label: tr("中文词库", "Chinese dictionary"),
                          help: tr("打拼音要用的词库（rime-ice，约 34 MB），单独下载。", "What pinyin types from (rime-ice, about 34 MB), downloaded separately."))
        field.actions = [SettingsAction.install]
        switch state {
        case let .downloading(share): field.status = tr("正在下载 \(Int(share * 100))%", "Downloading \(Int(share * 100))%")
        case let .failed(message): field.status = message
        case .missing, .installed: break
        }
        return [field]
    }
}

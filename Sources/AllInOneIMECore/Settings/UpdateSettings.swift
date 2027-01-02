import Foundation

public struct UpdateSettings: Sendable {
    public enum State: Equatable, Sendable {
        case unknown
        case checking
        case upToDate
        case available(String)
        case downloading(String, Double)
        case installing(String)
        case failed(String, version: String?)
    }

    var version: String
    var state: @Sendable () -> State
    var perform: @Sendable (String) async -> String?

    public init(version: String, state: @escaping @Sendable () -> State, perform: @escaping @Sendable (String) async -> String?) {
        (self.version, self.state, self.perform) = (version, state, perform)
    }
}

extension SettingsSchema {
    static let updateField = "update"

    mutating func add(_ updates: UpdateSettings, to fields: inout [Field]) {
        let store = store
        fields.append(updateButton(updates))
        add(
            toggle(
                "checkForUpdates", tr("自动检查更新", "Check for updates automatically"),
                tr("每天在后台查一次，有新版本就显示在这里。", "Once a day, in the background; a new version is shown here."),
                config.checkForUpdates, platforms: [.windows]), to: &fields
        ) { store.config.checkForUpdates = Self.bool($0) }
        if config.checkForUpdates {
            add(
                toggle(
                    "installsUpdates", tr("自动安装更新", "Install updates automatically"),
                    tr(
                        "在后台下载、检查，等你不打字的时候再装；关掉以后，只有你点「更新」才会安装。",
                        "Downloaded and checked in the background, then installed while you aren't typing. When off, an update is only installed when you click Update."
                    ),
                    config.installsUpdates, platforms: [.windows]), to: &fields
            ) { store.config.installsUpdates = Self.bool($0) }
            notifiesUpdates(&fields)
        }
        betaUpdates(&fields)
        add(
            toggle(
                "sendsInstallID", tr("每日检查更新时附带匿名安装 ID", "Send an anonymous install ID with the daily update check"),
                tr(
                    "一串随机字符，只用来数每天有多少台电脑在用，和你的账号、打的字都无关；关掉就删除。",
                    "Random characters that only count how many computers use AllInOneIME each day, tied to neither your account nor what you type; deleted when off."
                ),
                config.sendsInstallID, platforms: [.windows]), to: &fields
        ) { store.config.sendsInstallID = Self.bool($0) }
    }

    private func updateButton(_ updates: UpdateSettings) -> Field {
        let state = updates.state()
        var field = Field(id: Self.updateField, kind: .button, label: tr("版本 \(updates.version)", "Version \(updates.version)"))
        field.platforms = [.windows]
        field.actions = [SettingsAction.check]
        switch state {
        case .unknown: break
        case .checking: field.status = tr("正在查看…", "Checking…")
        case .upToDate: field.status = tr("已经是最新版本", "AllInOneIME is up to date")
        case let .failed(message, version):
            field.status = message
            if version != nil { field.actions = [SettingsAction.update] }
        case let .available(version), let .downloading(version, _), let .installing(version):
            field.label = tr("有新版本 \(version)（现在是 \(updates.version)）", "AllInOneIME \(version) is available (you have \(updates.version))")
            field.actions = [SettingsAction.update]
            if case let .downloading(_, share) = state {
                field.status = tr("正在下载 \(Int(share * 100))%", "Downloading \(Int(share * 100))%")
            }
            if case .installing = state { field.status = tr("正在安装…", "Installing…") }
        }
        return field
    }
}

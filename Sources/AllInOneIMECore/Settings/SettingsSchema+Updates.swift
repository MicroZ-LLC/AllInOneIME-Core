import Foundation

extension SettingsSchema {
    mutating func updateFields(_ fields: inout [Field]) {
        if platform == .windows, let updates { return add(updates, to: &fields) }
        let store = store
        add(
            toggle(
                "checkForUpdates", tr("自动检查更新", "Check for updates automatically"),
                tr(
                    "每天在后台看一次有没有新版本，有就在这里和菜单栏面板里提一句。",
                    "Once a day, in the background; a new version is mentioned here and in the menu bar panel."),
                config.checkForUpdates, platforms: [.mac]), to: &fields
        ) { store.config.checkForUpdates = Self.bool($0) }
        if config.checkForUpdates {
            add(
                toggle(
                    "installsUpdates", tr("自动安装更新", "Install updates automatically"),
                    tr(
                        "在后台下载、检查，等你不打字的时候再装；关掉以后，只有你点「更新」才会安装。",
                        "Downloaded and checked in the background, then installed while you aren't typing. When off, an update is only installed when you click Update."
                    ),
                    config.installsUpdates, platforms: [.mac]), to: &fields
            ) { store.config.installsUpdates = Self.bool($0) }
            add(
                toggle(
                    "notifiesUpdates", tr("有新版本时通知我", "Notify me when a new version is out"),
                    tr(
                        "没有自动安装的新版本，用系统通知提醒你，带「更新」和「不再提示」；不会弹出窗口。",
                        "Reminders of a new version that isn't installed automatically, with Update and Don't Show Again; never a window."),
                    config.notifiesUpdates, platforms: [.mac]), to: &fields
            ) { store.config.notifiesUpdates = Self.bool($0) }
        }
        add(
            toggle(
                "betaUpdates", tr("接收 beta 更新", "Get beta updates"),
                tr(
                    "比别人先用上新版本，可能会有问题。关掉以后留在现在这一版，等有更新的正式版再更新。",
                    "New versions before everyone else, which may have problems. When off, this Mac stays on the version it has until a newer stable one is out."
                ),
                config.betaUpdates, platforms: [.mac]), to: &fields
        ) { store.config.betaUpdates = Self.bool($0) }
    }
}

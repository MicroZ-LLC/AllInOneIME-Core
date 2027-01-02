extension SettingsSchema {
    var iconField: Field {
        let label = platform == .windows ? tr("在任务栏角落显示图标", "Show in the Taskbar Corner") : tr("在菜单栏显示图标", "Show in Menu Bar")
        return toggle(
            "menuBarIcon", label, tr("笔记、提醒和后台的 Claude 任务，点一下就下拉出来", "Your notes, reminders and Claude tasks, a click away"),
            config.menuBarIcon, platforms: [.mac, .windows])
    }
}

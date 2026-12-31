import Foundation

extension SettingsSchema {
    mutating func notes() -> [Field] {
        var fields: [Field] = []
        let store = store, platform = platform, notesFolder = notesFolder
        let notes = notesFolder.map(config.notes.withoutNotesApp) ?? config.notes
        add(
            choice(
                "notes.destination", tr("存到", "Save to"), value: .string(notes.destination.rawValue),
                choices: [
                    (Choice("notes", tr("备忘录", "Notes")), [.mac]), (Choice("notion", "Notion"), nil),
                    (Choice("folder", tr("文件夹（Obsidian 等）", "Folder (Obsidian or any)")), nil),
                ]), to: &fields
        ) { value in
            guard let destination = value.string.flatMap(NoteSettings.Destination.init(rawValue:)) else { return }
            if destination == .folder, store.config.notes.folderURL == nil, notesFolder == nil {
                throw SettingsProblem(
                    .badValue, field: "notes.destination",
                    message: platform == .mac
                        ? tr("还没选文件夹：笔记先存到备忘录", "No folder chosen: notes go to Notes until you choose one")
                        : tr("先在下面选一个文件夹", "Choose a folder below first"))
            }
            store.setNotesDestination(destination) { notesFolder?.path }
        }
        if notes.destination == .folder || platform != .mac {
            var folder = text("notes.folder", tr("文件夹（Obsidian 等）", "Folder (Obsidian or any)"), value: notes.folder.map(shown))
            folder.picker = .folder
            add(folder, to: &fields) { value in
                let path = value.string?.trimmingCharacters(in: .whitespaces) ?? ""
                guard !path.isEmpty else {
                    throw SettingsProblem(.badValue, field: "notes.folder", message: tr("选一个文件夹", "Choose a folder"))
                }
                store.setNotesFolder(path)
            }
        }
        if notes.destination == .notion {
            let source = APIKeys.source(account: NotionAPI.keyAccount, variables: [])
            add(
                secret(
                    "notes.notionToken", tr("令牌", "Token"),
                    tr("新建集成 → 内部 → 复制令牌", "New integration → Internal → copy the token"),
                    state: KeyState(source, ending: APIKeys.keyEnding(account: NotionAPI.keyAccount)),
                    missing: tr("还没有设置", "Not set yet"), removable: source == .keychain), to: &fields)
            var link = Field(
                id: "notes.notion", kind: .button, label: tr("页面或数据库链接", "Page or database link"),
                help: tr("在 Notion 里打开那个页面 → ··· → 连接 → 加上你的集成", "In Notion, open the page → ··· → Connections → add your integration"))
            link.placeholder = "https://www.notion.so/…"
            link.actions = [SettingsAction.test]
            link.textActions = [SettingsAction.test]
            link.status = outcome("notes.notion") ?? notes.notion?.label(language: UIText.language)
            add(link, to: &fields)
        }
        return fields
    }
}

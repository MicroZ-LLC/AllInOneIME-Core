import Foundation

public struct PersonalDictionarySettings: Sendable {
    public struct Shown: Sendable {
        public var dictionaries: [PersonalDictionary]
        public var kept: [String]
        public var status: String?
        public var isWorking: Bool

        public init(dictionaries: [PersonalDictionary] = [], kept: [String] = [], status: String? = nil, isWorking: Bool = false) {
            (self.dictionaries, self.kept) = (dictionaries, kept)
            (self.status, self.isWorking) = (status, isWorking)
        }
    }

    var shown: @Sendable () -> Shown
    var importing: @Sendable (URL) -> Void
    var remove: @Sendable (String) -> Void

    public init(
        shown: @escaping @Sendable () -> Shown, importing: @escaping @Sendable (URL) -> Void, remove: @escaping @Sendable (String) -> Void
    ) {
        (self.shown, self.importing, self.remove) = (shown, importing, remove)
    }
}

extension SettingsSchema {
    static let personalDictionariesField = "personalDictionaries"

    mutating func personalDictionaries(_ fields: inout [Field]) {
        guard let settings = personalDictionaries else { return }
        let shown = settings.shown()
        var list = Field(
            id: Self.personalDictionariesField, kind: .items, label: tr("个人词库", "Personal Dictionaries"),
            help: tr(
                "导入你的拼音词库（UTF-8 的 Rime .dict.yaml，最多 32 MiB）；再导入同名的会更新。副本只留在这台电脑上，不同步也不发给 AI；移除词库后，学到的词保留。每次改动都会重新编译拼音词库，中文输入暂停一分钟左右。",
                "Import your pinyin vocabulary (a UTF-8 Rime .dict.yaml, up to 32 MiB); the same name again updates it. Copies stay on this PC, never synced or sent to the AI; removing one keeps the words learned. Each change compiles pinyin's dictionary again, pausing Chinese input for a minute or so."
            ))
        (list.placeholder, list.picker) = (".dict.yaml", .file)
        list.status = shown.status ?? Self.keptCopies(shown.kept)
        list.items = shown.dictionaries.map {
            SettingsDocument.Item(
                id: $0.name, title: $0.name, detail: tr("\($0.fileName) · \($0.entryCount) 条", "\($0.fileName) · \($0.entryCount) entries"),
                actions: shown.isWorking ? nil : [SettingsAction.remove])
        }
        if !shown.isWorking { (list.actions, list.textActions) = ([SettingsAction.add], [SettingsAction.add]) }
        add(list, to: &fields)
        handlers[list.id] = { action in
            switch action.name {
            case SettingsAction.add:
                guard let path = Self.typedFile(action.value?.string) else {
                    return .failure(SettingsProblem(.badValue, field: action.field, message: SettingsService.badValue))
                }
                settings.importing(path)
            case SettingsAction.remove:
                guard let name = action.item else {
                    return .failure(SettingsProblem(.badValue, field: action.field, message: SettingsService.badValue))
                }
                settings.remove(name)
            default: return .failure(SettingsProblem(.notChangeable, field: action.field, message: SettingsService.notChangeable))
            }
            return .success(SettingsActionOutcome())
        }
    }

    private static func typedFile(_ text: String?) -> URL? {
        let path = (text ?? "").trimmingCharacters(in: .whitespacesAndNewlines.union(CharacterSet(charactersIn: "\"")))
        guard !path.isEmpty else { return nil }
        return URL(fileURLWithPath: NSString(string: path).expandingTildeInPath)
    }

    private static func keptCopies(_ kept: [String]) -> String? {
        guard !kept.isEmpty else { return nil }
        return tr(
            "词库文件夹里还有 \(kept.count) 个副本没列出：它们的清单丢了，也看不出是哪个词库。没有删掉，也不会用；需要的话请重新导入原文件，再从文件夹里删掉这些副本。",
            "\(kept.count) more copies in the dictionaries folder aren't listed: their list was lost, and they don't say which dictionary they are. They're kept as they are, and not used; to use one, import its source file again, then delete these copies from the folder."
        )
    }
}

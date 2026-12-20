import Foundation
import Testing
@testable import AllInOneIMECore

struct Cleanup079RemoveWordAcceptanceTests {
    static let catalogURL = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent()
        .deletingLastPathComponent().deletingLastPathComponent().appendingPathComponent("Resources/Localizable.xcstrings")

    struct Entry {
        var key: String
        var english: String
        var chinese: String?
        var translations: [String: String]
    }

    static func liveEntries() throws -> [Entry] {
        let root = try #require(try JSONSerialization.jsonObject(with: Data(contentsOf: catalogURL)) as? [String: Any])
        let strings = try #require(root["strings"] as? [String: Any])
        return strings.compactMap { key, value in
            guard let entry = value as? [String: Any], entry["extractionState"] as? String != "stale" else { return nil }
            let translations = (entry["localizations"] as? [String: Any] ?? [:]).compactMapValues {
                (($0 as? [String: Any])?["stringUnit"] as? [String: Any])?["value"] as? String
            }
            return Entry(key: key, english: translations["en"] ?? key, chinese: entry["comment"] as? String, translations: translations)
        }
    }

    static func isRemove(_ english: String) -> Bool {
        english.range(of: "remove", options: .caseInsensitive) != nil && english.range(of: "delete", options: .caseInsensitive) == nil
    }

    @Test func spanishAndFrenchSayQuitarAndRetirer() throws {
        let removes = try Self.liveEntries().filter { Self.isRemove($0.english) }
        try #require(removes.count >= 3, "the premise: the core's remove entries: \(removes.map(\.key))")
        var wrong: [String] = []
        for entry in removes.sorted(by: { $0.key < $1.key }) {
            if let es = entry.translations["es"], es.range(of: "elimin", options: .caseInsensitive) != nil {
                wrong.append("es \"\(entry.english)\": \(es)")
            }
            if let fr = entry.translations["fr"], fr.range(of: "supprim", options: .caseInsensitive) != nil {
                wrong.append("fr \"\(entry.english)\": \(fr)")
            }
        }
        #expect(wrong.isEmpty, "not Quitar / Retirer:\n\(wrong.joined(separator: "\n"))")
    }

    @Test func theSettingsDocumentsRemoveActionsSayYiChuInChinese() async {
        let chinese = await withInterfaceLanguage("zh") { UIText.settingsWindowStrings }
        #expect(chinese["action.removeKey"] == "移除…", "\(chinese["action.removeKey"] ?? "none")")
        #expect(chinese["confirm.removeKey"] == "移除「{name}」？", "\(chinese["confirm.removeKey"] ?? "none")")
        #expect(chinese["confirm.removeItem"] == "移除「{name}」？", "\(chinese["confirm.removeItem"] ?? "none")")
        let english = await withInterfaceLanguage("en") { UIText.settingsWindowStrings }
        #expect(english["action.removeKey"] == "Remove…" && english["confirm.removeKey"] == "Remove “{name}”?", "\(english)")
    }

    @Test func theDocumentsDeleteActionSaysRemoveAndKeepsItsID() async {
        let chinese = await withInterfaceLanguage("zh") { UIText.settingsWindowStrings }
        #expect(chinese["action.delete"] == "移除…", "\(chinese["action.delete"] ?? "none")")
        #expect(chinese["confirm.delete"] == "移除「{name}」？", "\(chinese["confirm.delete"] ?? "none")")
        let english = await withInterfaceLanguage("en") { UIText.settingsWindowStrings }
        #expect(english["action.delete"] == "Remove…", "\(english["action.delete"] ?? "none")")
        #expect(english["confirm.delete"] == "Remove “{name}”?", "\(english["confirm.delete"] ?? "none")")
        #expect(SettingsAction.delete == "delete")
    }

    @Test func theWindowsKeyStoreFailureSaysYiChu() async {
        let windows = await withInterfaceLanguage("zh") { Platform.$override.withValue(Platform(terms: .windows)) { SettingsStore.couldntRemoveKey } }
        #expect(windows == "无法从凭据管理器里移除：", "\(windows)")
        let mac = await withInterfaceLanguage("zh") { Platform.$override.withValue(Platform(terms: .mac)) { SettingsStore.couldntRemoveKey } }
        #expect(mac == "无法从钥匙串里移除：", "\(mac)")
        let english = await withInterfaceLanguage("en") { Platform.$override.withValue(Platform(terms: .windows)) { SettingsStore.couldntRemoveKey } }
        #expect(english == "Couldn't remove it from the Credential Manager: ", "\(english)")
    }

    @Test func theKeychainFailureSaysYiChu() throws {
        let entry = try #require(try Self.liveEntries().first { $0.key == "extensionKey.removeFailed" }, "no entry extensionKey.removeFailed")
        #expect(entry.chinese == "没能从钥匙串里移除：", "its Chinese: \(entry.chinese ?? "none")")
        #expect(entry.english == "Couldn't remove it from the keychain: ", "its English: \(entry.english)")
    }
}

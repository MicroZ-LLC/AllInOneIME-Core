import Foundation
import Testing
@testable import AllInOneIMECore

@Suite(.serialized)
struct MagicKeyRoundTenTextsAcceptanceTests {
    static let optionSpace = KeyShortcut(keyCode: 0x31, modifiers: .option, name: "⌥Space")
    static let commandSpace = KeyShortcut(keyCode: 0x31, modifiers: .command, name: "⌘Space")
    static let languages = ["en", "zh-Hans", "zh-Hant", "de", "es", "fr", "ja", "ko", "pt-BR"]

    static func app(_ name: String) -> MagicChordTaker {
        MagicChordTaker(kind: .app(bundleID: "com.example.app"), name: name)
    }

    static func control(_ usage: UInt16, _ name: String) -> KeyShortcut {
        KeyShortcut(usage: usage, modifiers: .control, name: name)
    }

    static func serve() {
        CatalogLookupForTests.serve(MagicKeyRoundEightCatalogData.servedKeys.union(["Space"]), in: Set(Cleanup079FalseTextAcceptanceTests.others))
    }

    static func spaced(_ name: String) -> String {
        guard let last = name.unicodeScalars.last, last.isASCII, CharacterSet.alphanumerics.contains(last) else { return name }
        return name + " "
    }

    static func expectedAppTaken(_ name: String, language: String) -> String {
        let row = MagicKeyRoundTenCatalogData.appTaken
        switch language {
        case "en": return "\(name) uses ⌥␣. Change it there, or pick another."
        case "zh-Hans": return "\(spaced(name))占用了 ⌥␣。请在该 App 里改掉，或换一个。"
        case "zh-Hant": return MagicKeyRoundTenCatalogData.filled(row.translations[language] ?? "", spaced(name), "⌥␣")
        default: return MagicKeyRoundTenCatalogData.filled(row.translations[language] ?? "", name, "⌥␣")
        }
    }

    static func expectedTurnOffFailed(_ names: String, language: String) -> String {
        let row = MagicKeyRoundTenCatalogData.turnOffFailed
        switch language {
        case "en": return "Saved. \(names) still uses ⌘␣; turn it off in System Settings."
        case "zh-Hans": return "已保存。\(spaced(names))仍在用 ⌘␣，请在系统设置里关掉它。"
        case "zh-Hant": return MagicKeyRoundTenCatalogData.filled(row.translations[language] ?? "", spaced(names), "⌘␣")
        default: return MagicKeyRoundTenCatalogData.filled(row.translations[language] ?? "", names, "⌘␣")
        }
    }

    @Test func theAppTakerReasonNamesTheAppOnceInEnglishAndChinese() {
        let raycast = Self.app("Raycast")
        #expect(raycast.reason(Self.optionSpace, language: "en") == "Raycast uses ⌥␣. Change it there, or pick another.")
        #expect(raycast.reason(Self.optionSpace, language: "zh-Hans") == "Raycast 占用了 ⌥␣。请在该 App 里改掉，或换一个。")
        let chinese = Self.app("企业微信")
        #expect(chinese.reason(Self.optionSpace, language: "zh-Hans") == "企业微信占用了 ⌥␣。请在该 App 里改掉，或换一个。")
        #expect(chinese.reason(Self.optionSpace, language: "en") == "企业微信 uses ⌥␣. Change it there, or pick another.")
        let outlook = Self.app("Microsoft Outlook")
        #expect(outlook.reason(Self.optionSpace, language: "zh-Hans") == "Microsoft Outlook 占用了 ⌥␣。请在该 App 里改掉，或换一个。")
        let takenReason = MagicKeyText.takenReason(chord: Self.optionSpace, takers: [raycast], language: "en")
        #expect(takenReason == "Raycast uses ⌥␣. Change it there, or pick another.", "\(takenReason)")
    }

    @Test(arguments: MagicKeyRoundTenTextsAcceptanceTests.languages)
    func theAppTakerReasonIsTheCatalogsTextInEveryLanguage(_ language: String) {
        Self.serve()
        for name in ["Raycast", "Microsoft Outlook", "企业微信"] {
            let found = Self.app(name).reason(Self.optionSpace, language: language)
            #expect(found == Self.expectedAppTaken(name, language: language), "\(language) \(name): found \"\(found)\"")
        }
    }

    @Test(arguments: MagicKeyRoundTenTextsAcceptanceTests.languages)
    func theAppTakerReasonContainsTheAppsNameExactlyOnce(_ language: String) {
        Self.serve()
        for name in ["Raycast", "Microsoft Outlook"] {
            let found = Self.app(name).reason(Self.optionSpace, language: language)
            #expect(found.components(separatedBy: name).count == 2, "\(language): \"\(found)\" does not name \(name) exactly once")
            let taken = MagicKeyText.takenReason(chord: Self.optionSpace, takers: [Self.app(name)], language: language)
            #expect(taken == found, "\(language): \(taken)")
        }
    }

    @Test func turnOffFailedSaysTheTakerStillUsesTheChordInEnglishAndChinese() {
        let english = MagicKeyText.turnOffFailed(chord: Self.commandSpace, names: "Spotlight", language: "en")
        #expect(english == "Saved. Spotlight still uses ⌘␣; turn it off in System Settings.", "\(english)")
        let chinese = MagicKeyText.turnOffFailed(chord: Self.commandSpace, names: "聚焦", language: "zh-Hans")
        #expect(chinese == "已保存。聚焦仍在用 ⌘␣，请在系统设置里关掉它。", "\(chinese)")
        let latin = MagicKeyText.turnOffFailed(chord: Self.commandSpace, names: "Spotlight", language: "zh-Hans")
        #expect(latin == "已保存。Spotlight 仍在用 ⌘␣，请在系统设置里关掉它。", "\(latin)")
        let other = MagicKeyText.turnOffFailed(chord: Self.optionSpace, names: "Alfred", language: "en")
        #expect(other == "Saved. Alfred still uses ⌥␣; turn it off in System Settings.", "\(other)")
    }

    @Test(arguments: MagicKeyRoundTenTextsAcceptanceTests.languages)
    func turnOffFailedIsTheCatalogsTextWithTheNamesAndTheChordFilledIn(_ language: String) {
        Self.serve()
        for names in ["Spotlight", "聚焦"] {
            let found = MagicKeyText.turnOffFailed(chord: Self.commandSpace, names: names, language: language)
            #expect(found == Self.expectedTurnOffFailed(names, language: language), "\(language) \(names): found \"\(found)\"")
        }
    }

    @Test func nothingArrivedNamesBothPossibleTakers() {
        let english = MagicKeyText.nothingArrived(language: "en")
        #expect(english == "That key combination didn't arrive. macOS or another app may use it.", "\(english)")
        let chinese = MagicKeyText.nothingArrived(language: "zh-Hans")
        #expect(chinese == "没有收到这个组合键。可能被 macOS 或别的 App 占用了。", "\(chinese)")
    }

    @Test(arguments: ["zh-Hant", "de", "es", "fr", "ja", "ko", "pt-BR"])
    func nothingArrivedInTheOtherLanguagesIsTheCatalogsText(_ language: String) throws {
        Self.serve()
        let wanted = try #require(MagicKeyRoundTenCatalogData.nothingArrived.translations[language])
        let found = MagicKeyText.nothingArrived(language: language)
        #expect(found == wanted, "\(language): found \"\(found)\", wanted \"\(wanted)\"")
    }

    @Test func theControlLetterReasonIsTheEditingAndTerminalShortcutInChineseAndUnchangedInEnglish() {
        let cases: [(KeyShortcut, String, String)] = [
            (Self.control(0x04, "⌃A"), "⌃A edits text and controls terminals.", "⌃A 是文本编辑和终端的快捷键。"),
            (Self.control(0x08, "⌃E"), "⌃E edits text and controls terminals.", "⌃E 是文本编辑和终端的快捷键。"),
        ]
        for (chord, english, chinese) in cases {
            #expect(MagicChordProblem.editingKey.message(chord, language: "en") == english, "en \(chord.name)")
            #expect(MagicChordProblem.editingKey.message(chord, language: "zh-Hans") == chinese, "zh \(chord.name)")
        }
    }

    @Test func theOtherEditingKeyReasonIsUnchanged() {
        let optionLeft = KeyShortcut(keyCode: 0x7B, modifiers: .option, name: "⌥←")
        #expect(MagicChordProblem.editingKey.message(optionLeft, language: "en") == "⌥← is an editing key in text fields.")
        #expect(MagicChordProblem.editingKey.message(optionLeft, language: "zh-Hans") == "⌥← 是文本框的编辑键。")
    }

    @Test(arguments: ["zh-Hant", "de", "es", "fr", "ja", "ko", "pt-BR"])
    func theControlLetterReasonKeepsItsTranslation(_ language: String) throws {
        Self.serve()
        let row = try #require(MagicKeyRoundEightCatalogData.rows.first { $0.key == MagicKeyRoundTenCatalogData.controlReasonKey })
        let template = try #require(row.translations[language])
        let found = MagicChordProblem.editingKey.message(Self.control(0x04, "⌃A"), language: language)
        #expect(found == template.replacingOccurrences(of: "%@", with: "⌃A"), "\(language): \(found)")
    }

    @Test func noRoundTenTextHasThreeDotsAndAChineseOneHasNoCurlyQuotes() {
        Self.serve()
        for language in Self.languages {
            let texts = [MagicKeyText.nothingArrived(language: language),
                         MagicKeyText.turnOffFailed(chord: Self.commandSpace, names: "Spotlight", language: language),
                         Self.app("Raycast").reason(Self.optionSpace, language: language)]
            for text in texts {
                #expect(!text.contains("..."), "\(language): \(text)")
                if language.hasPrefix("zh") { #expect(!text.contains("“") && !text.contains("”"), "\(language): \(text)") }
            }
        }
    }
}

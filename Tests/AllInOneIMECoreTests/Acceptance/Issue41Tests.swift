import Foundation
import Testing
@testable import AllInOneIMECore

private enum Issue41 {
    struct Languages: UserLanguages { var preferred: [String] }

    static func onMac<T>(preferring languages: [String], _ body: () throws -> T) rethrows -> T {
        var platform = Platform.current
        platform.userLanguages = Languages(preferred: languages)
        return try Platform.$override.withValue(platform) { try body() }
    }

    static let fixed = #"{"inputLanguages": ["zh", "en"], "outputLanguages": ["en"]}"#
    static let midEdit = #"{"inputLanguages": ["zh", "en"], "outputLanguages": ["en"],"#

    static func configFile(_ text: String) throws -> URL {
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent("issue41-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        let url = folder.appendingPathComponent("config.json")
        try Data(text.utf8).write(to: url)
        return url
    }

    static func rimeStarts(configAt url: URL, written: ChineseCharacters.Written) {
        if let config = try? Config.load(from: url) { written.wrote(config.typedChinese) }
    }

    static func focus(configAt url: URL, written: ChineseCharacters.Written) -> ChineseCharacters? {
        guard let config = try? Config.load(from: url) else { return nil }
        return written.changed(config)
    }
}

struct Issue41Tests {
    @Test(arguments: [("zh-Hant-TW", ChineseCharacters.taiwan), ("zh-HK", .hongkong), ("zh-Hant", .taiwan)])
    func theCandidatesFollowTheSystemsLanguagesAfterALaunchWithABrokenConfig(_ language: String,
                                                                          _ characters: ChineseCharacters) throws {
        let url = try Issue41.configFile(Issue41.midEdit)
        defer { try? FileManager.default.removeItem(at: url.deletingLastPathComponent()) }
        let written = ChineseCharacters.Written()
        #expect(throws: (any Error).self) { try Config.load(from: url) }
        Issue41.onMac(preferring: ["zh-Hans-CN", "en-US"]) { Issue41.rimeStarts(configAt: url, written: written) }

        try Data(Issue41.fixed.utf8).write(to: url)
        for _ in 0..<3 {
            let now = Issue41.onMac(preferring: ["zh-Hans-CN", "en-US"]) { Issue41.focus(configAt: url, written: written) }
            #expect(now == nil || now == .simplified, "a Simplified Mac's patch is Simplified's: \(String(describing: now))")
        }

        let config = try Config.load(from: url)
        #expect(config.chineseCharacters == nil)
        #expect(Issue41.onMac(preferring: [language, "en-US"]) { config.typedChinese } == characters)
        #expect(Issue41.onMac(preferring: [language, "en-US"]) { config.typedLanguage(.chinese) } == characters.language)
        let switched = Issue41.onMac(preferring: [language, "en-US"]) { Issue41.focus(configAt: url, written: written) }
        #expect(switched == characters,
                "the Mac now prefers \(language): the chip says \(characters.rawValue), but the candidates are not to follow (\(String(describing: switched)))")
        let again = Issue41.onMac(preferring: [language, "en-US"]) { Issue41.focus(configAt: url, written: written) }
        #expect(again == nil, "asked once: \(String(describing: again))")
        let back = Issue41.onMac(preferring: ["zh-Hans-CN", "en-US"]) { Issue41.focus(configAt: url, written: written) }
        #expect(back == .simplified, "the Mac prefers Simplified again: \(String(describing: back))")
    }

    @Test func nothingWrittenYetIsAChange() {
        let absent = Issue41.onMac(preferring: ["zh-Hant-TW"]) { () -> ChineseCharacters? in
            var config = Config.default
            config.inputLanguages = [.chinese, .english]
            config.chineseCharacters = nil
            return ChineseCharacters.Written().changed(config)
        }
        #expect(absent == .taiwan, "nothing written since Rime started, on a Mac preferring zh-Hant-TW: \(String(describing: absent))")
    }
}

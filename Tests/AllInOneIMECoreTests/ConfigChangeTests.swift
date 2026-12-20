import AllInOneIMETestSupport
import Foundation
import Testing
@testable import AllInOneIMECore

struct ConfigChangeTests {
    static let file = """
        {
          "uiLanguage": "en",
          "aLaterVersionsKey" : {"kept": [1, 2.50, "as is"]},
          "customCommands" : [
            {"name": "polite", "type": "prompt", "prompt": "Make it polite"},
            {"name": "wrong", "type": "suggestions", "prefix": "W-", "argv": ["/bin/echo"], "minChars": "two"},
            {"name": "later", "type": "aLaterType", "what": 1}
          ],
          "appProfiles" : {"com.apple.mail": {"noAI": true, "aLaterField": "kept"}}
        }

        """

    func url(_ text: String = Self.file) throws -> URL {
        let folder = TestScratch.temporary("config-change-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        let url = folder.appendingPathComponent("config.json")
        try Data(text.utf8).write(to: url)
        return url
    }

    func text(_ url: URL) throws -> String { String(decoding: try Data(contentsOf: url), as: UTF8.self) }

    @Test func aMenuChangeKeepsWhatThisVersionDoesntKnow() throws {
        let url = try url()
        let changed = try Config.change(at: url) { $0.uiLanguage = "fr" }
        #expect(changed.uiLanguage == "fr")
        let written = try text(url)
        #expect(written.contains("\"fr\""), "\(written)")
        #expect(written.contains(#"{"kept": [1, 2.50, "as is"]}"#), "\(written)")
        #expect(written.contains(#"{"name": "wrong", "type": "suggestions", "prefix": "W-", "argv": ["/bin/echo"], "minChars": "two"}"#))
        #expect(written.contains(#"{"name": "later", "type": "aLaterType", "what": 1}"#))
        let config = try Config.load(from: url)
        #expect(config.uiLanguage == "fr")
        #expect(config.refusedCustomCommands.map(\.name) == ["wrong"] && config.unreadCustomCommands.count == 1)
        #expect(config.customCommands.map(\.name) == ["polite"])
    }

    @Test func anAppsChangeKeepsItsUnknownField() throws {
        let url = try url()
        try Config.change(at: url) { $0.changeProfile(for: "com.apple.mail", dropsEmpty: true) { $0.typeOut = true } }
        let written = try text(url)
        #expect(written.contains(#""aLaterField""#) && written.contains(#""aLaterVersionsKey""#), "\(written)")
        #expect(try Config.load(from: url).profile(for: "com.apple.mail") == AppProfile(typeOut: true, noAI: true))
    }

    @Test func nothingChangedOrNothingToReadOrNoFile() throws {
        let url = try url()
        let before = try FileManager.default.attributesOfItem(atPath: url.path)[.modificationDate] as? Date
        try Config.change(at: url) { $0.uiLanguage = "en" }
        #expect(try text(url) == Self.file)
        #expect(try FileManager.default.attributesOfItem(atPath: url.path)[.modificationDate] as? Date == before)

        let broken = try self.url("{ not json")
        #expect(throws: ConfigError.self) { try Config.change(at: broken) { $0.typeOut = true } }
        #expect(try text(broken) == "{ not json")

        let none = try self.url().deletingLastPathComponent().appendingPathComponent("none.json")
        try Config.change(at: none) { $0.typeOut = true }
        #expect(try Config.load(from: none).typeOut)
    }
}

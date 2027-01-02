import AllInOneIMETestSupport
import Foundation
import Testing
@testable import AllInOneIMECore

@Suite(MemorySecrets())
struct SettingsFilesTests {
    final class Opened: Sendable {
        let files = Locked<[String]>(initialState: [])
        var names: [String] { files.withLock { $0 } }
    }

    private func rig() throws -> (SettingsRig, Opened, URL) {
        let folder = TestScratch.temporary("settings-files-\(UUID().uuidString)", isDirectory: true)
        let words = folder.appendingPathComponent("words/jargon.txt")
        let (rig, opened) = (try SettingsRig(#""jargonFile": "\#(words.path)""#), Opened())
        #expect(rig.field("configFile")?.actions == nil && rig.field("rimeFolder") == nil)
        rig.service.files = SettingsFiles(rimeFolder: folder.appendingPathComponent("rime", isDirectory: true)) { file in
            opened.files.withLock { $0.append(file.lastPathComponent) }
            return file.lastPathComponent == "rime" ? "No program opens it" : nil
        }
        return (rig, opened, folder)
    }

    @Test func theConfigFileAndTheRimeFolderOpen() async throws {
        let (rig, opened, folder) = try rig()
        #expect(rig.field("configFile")?.actions == ["open"] && rig.field("rimeFolder")?.actions == ["open"])
        #expect(await rig.perform("configFile", "open") == nil)
        #expect(await rig.perform("rimeFolder", "open")?.message == "No program opens it")
        #expect(opened.names == ["config.json", "rime"] && FileManager.default.fileExists(atPath: folder.appendingPathComponent("rime").path))
    }

    @Test func theJargonListIsMadeOnceThenOpened() async throws {
        let (rig, opened, folder) = try rig()
        let file = folder.appendingPathComponent("words/jargon.txt")
        #expect(rig.field("jargonFile")?.status == "Not set" && rig.field("jargonFile")?.actions == ["new"])
        #expect(await rig.perform("jargonFile", "new") == nil)
        #expect(try String(contentsOf: file, encoding: .utf8) == JargonLibrary.template && opened.names == ["jargon.txt"])
        #if !os(Windows)
        #expect(try FileManager.default.attributesOfItem(atPath: file.path)[.posixPermissions] as? Int == 0o600)
        #endif
        try Data("PR: pull request\nLGTM\n".utf8).write(to: file)
        #expect(rig.field("jargonFile")?.status == "2 terms" && rig.field("jargonFile")?.actions == ["open"])
        #expect(await rig.perform("jargonFile", "open") == nil)
        #expect(try String(contentsOf: file, encoding: .utf8).hasPrefix("PR: ") && opened.names.count == 2)
    }
}

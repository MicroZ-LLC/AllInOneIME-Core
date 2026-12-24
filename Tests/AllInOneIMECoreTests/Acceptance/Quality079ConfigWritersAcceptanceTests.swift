import AllInOneIMETestSupport
import Foundation
import Testing
@testable import AllInOneIMECore

struct Quality079ConfigWritersAcceptanceTests {
    enum Damage: String, CaseIterable, Sendable, CustomTestStringConvertible {
        case notJSON
        case noReadPermission
        var testDescription: String { rawValue }
    }

    enum Writer: String, CaseIterable, Sendable, CustomTestStringConvertible {
        case configChange, settingsStoreSave, englishWordsWrite, aiConfigApplying, iCloudWriteConfig, iCloudSyncRun
        case extensionQuarantine, extensionEnable, writeRenames, migrateGeminiCLISession, removeRepeatedLanguages
        case rewriteStyleMigration, writeIfMissing
        var testDescription: String { rawValue }

        func run(at url: URL, scratch: URL) {
            switch self {
            case .configChange:
                _ = try? Config.change(at: url) { $0.typeOut = true }
            case .settingsStoreSave:
                let store = SettingsStore(configURL: url)
                store.config.typeOut = true
                store.save()
            case .englishWordsWrite:
                _ = try? EnglishWords.write([.learn("Quokkaword")], at: url)
            case .aiConfigApplying:
                _ = try? AIConfig.applying([.flag(.typeOut, true)], at: url)
            case .iCloudWriteConfig:
                var config = Config.default
                config.typeOut = true
                _ = try? ICloudSync.writeConfig(config, readAs: .default, keys: ["typeOut"], at: url)
            case .iCloudSyncRun:
                let drive = scratch.appendingPathComponent("drive")
                try? FileManager.default.createDirectory(at: drive, withIntermediateDirectories: true)
                _ = ICloudSyncEngine(folder: ICloudSyncFolder(url: drive.appendingPathComponent("AllInOneIME")), configURL: url,
                                     stateURL: scratch.appendingPathComponent("state.json"),
                                     questionsURL: scratch.appendingPathComponent("questions.json")).run()
            case .extensionQuarantine:
                _ = try? ExtensionSources.quarantineConfigFile(at: url, statuses: [:], root: scratch)
            case .extensionEnable:
                let source = ExtensionSource(url: "https://example.com/quality079.git")
                try? ExtensionSources.enableInConfigFile(source, at: url, quarantining: [:], root: scratch)
            case .writeRenames:
                _ = try? Config.writeRenames([(old: "alpha", new: "beta")], at: url)
            case .migrateGeminiCLISession:
                _ = try? Config.migrateGeminiCLISession(at: url) { true }
            case .removeRepeatedLanguages:
                try? Doctor.removeRepeatedLanguages(at: url)
            case .rewriteStyleMigration:
                _ = try? Config.writeRewriteStyleMigration(at: url, language: "en")
            case .writeIfMissing:
                _ = try? Config.default.writeIfMissing(to: url)
            }
        }
    }

    static let covered: Set<String> = ["configChange/notJSON", "settingsStoreSave/notJSON", "englishWordsWrite/notJSON"]

    static var cases: [(Writer, Damage)] {
        Writer.allCases.flatMap { writer in Damage.allCases.map { (writer, $0) } }
            .filter { !covered.contains("\($0.0.rawValue)/\($0.1.rawValue)") }
    }

    static let userFile = Data("""
    {
      "customCommands" : [ { "name" : "alpha", "prompt" : "do alpha", "type" : "prompt" } ],
      "inputLanguages" : [ "en", "zh", "en" ],
      "maxTokens" : 1234,
      "outputLanguages" : [ "fr", "fr" ],
      "questionBackend" : "geminiSession",
      "rewriteStyles" : [ "formal" ],
      "typeOut" : false
    }

    """.utf8)

    @Test(arguments: cases.filter { $0.1 == .notJSON })
    func noWriterReplacesAConfigItCouldNotRead(_ writer: Writer, _ damage: Damage) throws {
        try Self.check(writer, damage)
    }

    @Test(.enabled(if: Quality079Permissions.hold, "this process reads a 000 file (root): the case can't be made"),
          arguments: cases.filter { $0.1 == .noReadPermission }.map(\.0))
    func noWriterReplacesAConfigItHasNoPermissionToRead(_ writer: Writer) throws {
        try Self.check(writer, .noReadPermission)
    }

    static func check(_ writer: Writer, _ damage: Damage) throws {
        let folder = TestScratch.temporary("aio-quality079-config-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        defer { Quality079StoresAcceptanceTests.Place.allowAll(in: folder) }
        let url = folder.appendingPathComponent("config.json")
        let original: Data
        switch damage {
        case .notJSON:
            original = Self.userFile.prefix(Self.userFile.count / 2)
            try original.write(to: url)
        case .noReadPermission:
            original = Self.userFile
            try original.write(to: url)
            try FileManager.default.setAttributes([.posixPermissions: 0o000], ofItemAtPath: url.path)
            try #require(!FileManager.default.isReadableFile(atPath: url.path), "setup: the 000 file is readable")
        }
        let scratch = folder.appendingPathComponent("scratch", isDirectory: true)
        try FileManager.default.createDirectory(at: scratch, withIntermediateDirectories: true)
        writer.run(at: url, scratch: scratch)
        #expect(Self.survives(original, at: url, in: folder), "\(writer) wrote over a config.json it could not read (\(damage))")
    }

    static func survives(_ original: Data, at url: URL, in folder: URL) -> Bool {
        Quality079StoresAcceptanceTests.Place.allowAll(in: folder)
        if (try? Data(contentsOf: url)) == original { return true }
        let names = (try? FileManager.default.contentsOfDirectory(atPath: folder.path)) ?? []
        return names.contains { (try? Data(contentsOf: folder.appendingPathComponent($0))) == original }
    }

    @Test func aSyncRunNeverReplacesAConfigThatBecameUnparsableBeforeItsWrite() throws {
        try Self.checkIncoming(.notJSON)
    }

    @Test(.enabled(if: Quality079Permissions.hold, "this process reads a 000 file (root): the case can't be made"))
    func aSyncRunNeverReplacesAConfigThatLostItsReadPermissionBeforeItsWrite() throws {
        try Self.checkIncoming(.noReadPermission)
    }

    final class Hook: @unchecked Sendable {
        var called = false
        var original: Data?
    }

    static func checkIncoming(_ damage: Damage) throws {
        let world = ProbeWorld()
        let drive = world.drive("quality079-config-incoming")
        let a = ProbeMac("q079-cA", in: world, drive: drive), b = ProbeMac("q079-cB", in: world, drive: drive)
        a.sync(at: pt(1)); b.sync(at: pt(2)); a.sync(at: pt(3))
        b.edit(at: pt(4)) { $0.maxTokens = 3333 }
        b.sync(at: pt(5))
        var engine = a.engine
        engine.now = { pt(6) }
        let hook = Hook()
        engine.writeConfig = { config, old, keys, url in
            hook.called = true
            let bytes = try Data(contentsOf: url)
            switch damage {
            case .notJSON:
                hook.original = bytes.prefix(bytes.count / 2)
                try hook.original?.write(to: url)
            case .noReadPermission:
                hook.original = bytes
                try FileManager.default.setAttributes([.posixPermissions: 0o000], ofItemAtPath: url.path)
            }
            return try ICloudSync.writeConfig(config, readAs: old, keys: keys, at: url)
        }
        let report = engine.run()
        try #require(hook.called, "setup: the run wrote no incoming value (\(report.outcome))")
        let original = try #require(hook.original)
        #expect(Self.survives(original, at: engine.configURL, in: a.dir),
                "the sync run wrote over a config.json it could not read (\(damage); \(report.outcome))")
    }
}

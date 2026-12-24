#if !os(Windows)
import AllInOneIMETestSupport
import Foundation
import Testing
@testable import AllInOneIMECore
#if canImport(Darwin)
import Darwin
#elseif canImport(Glibc)
import Glibc
#elseif canImport(Musl)
import Musl
#endif

struct Quality079PrivateConfigFilesAcceptanceTests {
    typealias Writer = Quality079ConfigWritersAcceptanceTests.Writer

    static let changing: [Writer] = Writer.allCases.filter { ![.iCloudSyncRun, .extensionQuarantine, .writeIfMissing].contains($0) }

    static let creating: [Writer] = [.configChange, .settingsStoreSave, .englishWordsWrite, .aiConfigApplying, .iCloudWriteConfig, .writeIfMissing]

    static func mode(_ url: URL) -> Int? {
        (try? FileManager.default.attributesOfItem(atPath: url.path))?[.posixPermissions] as? Int
    }

    static func octal(_ mode: Int?) -> String { mode.map { "0" + String($0, radix: 8) } ?? "<none>" }

    static func setMode(_ mode: Int, _ url: URL) throws {
        try FileManager.default.setAttributes([.posixPermissions: mode], ofItemAtPath: url.path)
    }

    static func place(_ test: String, make: Bool = true, mode folderMode: Int = 0o755) throws -> (root: URL, folder: URL, config: URL, scratch: URL) {
        let root = TestScratch.temporary("aio-q079-private-\(test)-\(UUID().uuidString)", isDirectory: true)
        let folder = root.appendingPathComponent("allinoneime", isDirectory: true)
        let scratch = root.appendingPathComponent("scratch", isDirectory: true)
        try FileManager.default.createDirectory(at: scratch, withIntermediateDirectories: true)
        if make {
            try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
            try setMode(folderMode, folder)
        }
        return (root, folder, folder.appendingPathComponent("config.json"), scratch)
    }

    static func userConfig(at url: URL, mode: Int) throws {
        try Quality079ConfigWritersAcceptanceTests.userFile.write(to: url)
        try setMode(mode, url)
        try #require(Self.mode(url) == mode, "setup: the file is \(octal(Self.mode(url))), not \(octal(mode))")
    }

    static func intact(_ url: URL) -> Bool {
        guard let data = try? Data(contentsOf: url),
              let object = (try? JSONSerialization.jsonObject(with: data)) as? [String: Any] else { return false }
        return (object["maxTokens"] as? Int) == 1234
    }

    enum UmaskWrite: String, Codable, Sendable {
        case configWrite
        case settingsSave
    }

    static func underUmask(_ mask: Int, _ write: UmaskWrite, at path: String) async {
        await #expect(processExitsWith: .success, "\(write) under umask \(octal(mask)) failed in its child process") { [mask, write, path] in
            umask(mode_t(mask))
            let url = URL(fileURLWithPath: path)
            switch write {
            case .configWrite:
                do { try Config.default.write(to: url) } catch { exit(EXIT_FAILURE) }
            case .settingsSave:
                let store = SettingsStore(configURL: url)
                store.config.typeOut = true
                store.save()
                if store.saveError != nil { exit(EXIT_FAILURE) }
            }
            exit(EXIT_SUCCESS)
        }
    }

    static func changed(_ url: URL, by writer: Writer) -> Bool {
        guard let data = try? Data(contentsOf: url),
              let object = (try? JSONSerialization.jsonObject(with: data)) as? [String: Any] else { return false }
        switch writer {
        case .englishWordsWrite: return (object[Config.englishWordsKey] as? [String])?.contains("Quokkaword") == true
        default: return object["typeOut"] as? Bool == true
        }
    }

    @Test(arguments: creating)
    func aConfigMadeByAnyWriterIsTheUsersOnly(_ writer: Writer) throws {
        let place = try Self.place("fresh-\(writer.rawValue)", make: false)
        writer.run(at: place.config, scratch: place.scratch)
        try #require(FileManager.default.fileExists(atPath: place.config.path), "setup: \(writer) made no config.json")
        #expect(Self.mode(place.config) == 0o600, "\(writer) made config.json \(Self.octal(Self.mode(place.config)))")
        #expect(Self.mode(place.folder) == 0o700, "\(writer) made the config folder \(Self.octal(Self.mode(place.folder)))")
    }

    @Test func aConfigFolderThatExistsKeepsItsMode() throws {
        let place = try Self.place("folder-kept", mode: 0o755)
        try Config.default.write(to: place.config)
        #expect(Self.mode(place.config) == 0o600, "config.json is \(Self.octal(Self.mode(place.config)))")
        #expect(Self.mode(place.folder) == 0o755, "the folder that was there is now \(Self.octal(Self.mode(place.folder)))")
    }

    @Test(arguments: [mode_t(0o000), mode_t(0o077), mode_t(0o022)])
    func aFreshConfigIs0600WhateverTheUmask(_ mask: mode_t) async throws {
        let place = try Self.place("umask-\(mask)", make: false)
        await Self.underUmask(Int(mask), .configWrite, at: place.config.path)
        #expect(Self.mode(place.config) == 0o600, "umask \(Self.octal(Int(mask))): config.json is \(Self.octal(Self.mode(place.config)))")
        #expect(Self.mode(place.folder) == 0o700, "umask \(Self.octal(Int(mask))): the folder is \(Self.octal(Self.mode(place.folder)))")
    }

    @Test(arguments: [mode_t(0o000), mode_t(0o077)])
    func aSettingsSaveGives0600WhateverTheUmask(_ mask: mode_t) async throws {
        let place = try Self.place("umask-save-\(mask)")
        try Self.userConfig(at: place.config, mode: 0o644)
        await Self.underUmask(Int(mask), .settingsSave, at: place.config.path)
        #expect(Self.mode(place.config) == 0o600, "umask \(Self.octal(Int(mask))): config.json is \(Self.octal(Self.mode(place.config)))")
        #expect(Self.changed(place.config, by: .settingsStoreSave), "umask \(Self.octal(Int(mask))): the save's change isn't in config.json")
        #expect(Self.intact(place.config), "the user's other settings are gone")
    }

    @Test(arguments: changing)
    func aWideConfigIsNarrowedAtTheNextWriteOfAnyWriter(_ writer: Writer) throws {
        let place = try Self.place("narrow-\(writer.rawValue)")
        try Self.userConfig(at: place.config, mode: 0o644)
        writer.run(at: place.config, scratch: place.scratch)
        try #require((try? Data(contentsOf: place.config)) != Quality079ConfigWritersAcceptanceTests.userFile,
                     "setup: \(writer) wrote nothing")
        #expect(Self.mode(place.config) == 0o600, "after \(writer) config.json is \(Self.octal(Self.mode(place.config)))")
        #expect(Self.intact(place.config), "\(writer) lost the user's other settings")
        let store = SettingsStore(configURL: place.config)
        store.config.maxTokens = 1234
        store.config.typeOutVaries.toggle()
        store.save()
        #expect(Self.mode(place.config) == 0o600, "after \(writer) and a Settings save config.json is \(Self.octal(Self.mode(place.config)))")
    }

    @Test(arguments: [0o640, 0o604, 0o666, 0o660])
    func anyGroupOrOthersBitIsDroppedAtTheNextSave(_ wide: Int) throws {
        let place = try Self.place("narrow-\(String(wide, radix: 8))")
        try Self.userConfig(at: place.config, mode: wide)
        _ = try Config.change(at: place.config) { $0.typeOut = true }
        #expect(Self.mode(place.config) == 0o600, "\(Self.octal(wide)) became \(Self.octal(Self.mode(place.config)))")
        #expect(Self.intact(place.config))
    }

    @Test func aSyncRunsWriteOfAnIncomingValueNarrows() throws {
        let world = ProbeWorld()
        let drive = world.drive("q079-private-config")
        let a = ProbeMac("q079-pA", in: world, drive: drive), b = ProbeMac("q079-pB", in: world, drive: drive)
        a.sync(at: pt(1)); b.sync(at: pt(2)); a.sync(at: pt(3))
        b.edit(at: pt(4)) { $0.maxTokens = 3333 }
        b.sync(at: pt(5))
        try Self.setMode(0o644, a.engine.configURL)
        let report = a.sync(at: pt(6))
        try #require(a.config.maxTokens == 3333, "setup: the run took nothing in (\(report.outcome))")
        #expect(Self.mode(a.engine.configURL) == 0o600, "after the sync run config.json is \(Self.octal(Self.mode(a.engine.configURL)))")
    }

    @Test func aJargonListWrittenByASyncRunIsTheUsersOnly() throws {
        let world = ProbeWorld()
        let drive = world.drive("q079-private-jargon")
        let b = ProbeMac("q079-jB", in: world, drive: drive)
        b.jargon("bandwidth: time and attention\n", at: pt(0))
        b.sync(at: pt(1))
        let a = ProbeMac("q079-jA", in: world, drive: drive)
        let jargon = a.dir.appendingPathComponent("jargon.txt")
        a.sync(at: pt(2))
        try #require(a.jargonText.contains("bandwidth"), "setup: the list didn't arrive (\(a.jargonText))")
        #expect(Self.mode(jargon) == 0o600, "the jargon list the run made is \(Self.octal(Self.mode(jargon)))")

        try Self.setMode(0o644, jargon)
        b.jargon("bandwidth: time and attention\nleverage: a way in\n", at: pt(3))
        b.sync(at: pt(4))
        a.sync(at: pt(5))
        try #require(a.jargonText.contains("leverage"), "setup: the change didn't arrive (\(a.jargonText))")
        #expect(Self.mode(jargon) == 0o600, "the 0644 jargon list the run replaced is \(Self.octal(Self.mode(jargon)))")
    }

    @Test(arguments: changing)
    func aLinkedConfigStaysALinkAndItsFileIsWritten(_ writer: Writer) throws {
        let place = try Self.place("link-\(writer.rawValue)")
        let repository = place.root.appendingPathComponent("dotfiles", isDirectory: true)
        try FileManager.default.createDirectory(at: repository, withIntermediateDirectories: true)
        let target = repository.appendingPathComponent("allinoneime-config.json")
        try Self.userConfig(at: target, mode: 0o644)
        try FileManager.default.createSymbolicLink(at: place.config, withDestinationURL: target)
        writer.run(at: place.config, scratch: place.scratch)
        let link = try? FileManager.default.destinationOfSymbolicLink(atPath: place.config.path)
        #expect(link == target.path, "\(writer) replaced the link with a plain file (\(String(describing: link)))")
        #expect((try? Data(contentsOf: target)) != Quality079ConfigWritersAcceptanceTests.userFile,
                "\(writer)'s change didn't reach the linked file")
        #expect(Self.intact(target), "\(writer) lost the user's settings in the linked file")
        #expect(Self.mode(target) == 0o644, "\(writer) changed the linked file's mode to \(Self.octal(Self.mode(target)))")
    }

    @Test(arguments: [Writer.settingsStoreSave, .configChange, .englishWordsWrite, .iCloudWriteConfig])
    func aReadOnlyConfigIsWrittenAndNotWidened(_ writer: Writer) throws {
        let place = try Self.place("readonly-\(writer.rawValue)")
        defer { try? Self.setMode(0o600, place.config) }
        try Self.userConfig(at: place.config, mode: 0o400)
        try #require(!Self.changed(place.config, by: writer), "setup: the file already has \(writer)'s change")
        writer.run(at: place.config, scratch: place.scratch)
        #expect(Self.changed(place.config, by: writer), "\(writer)'s change isn't in a read-only config.json: the save did nothing")
        #expect(Self.intact(place.config), "\(writer) lost the user's settings in a read-only config.json")
        #expect(Self.mode(place.config) == 0o400, "\(writer) made a 0400 config.json \(Self.octal(Self.mode(place.config)))")
    }
}
#endif

import AllInOneIMETestSupport
import Foundation
import Testing
@testable import AllInOneIMECore

/// `StoreFile`: a store's file told apart as missing, unreadable, undecodable or read, so that no store takes one it
/// couldn't read for one that isn't there (and a shell's legacy file is deleted only once it was really read).
struct StoreFileTests {
    private static func folder() throws -> URL {
        let folder = TestScratch.temporary("aio-store-file-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        return folder
    }

    private static func clean(_ folder: URL) {
        try? FileManager.default.setAttributes([.posixPermissions: 0o700], ofItemAtPath: folder.path)
        for name in (try? FileManager.default.contentsOfDirectory(atPath: folder.path)) ?? [] {
            try? FileManager.default.setAttributes([.posixPermissions: 0o600], ofItemAtPath: folder.appendingPathComponent(name).path)
        }
        try? FileManager.default.removeItem(at: folder)
    }

    @Test func missingEmptyAndReadAreToldApart() throws {
        let folder = try Self.folder()
        defer { Self.clean(folder) }
        let url = folder.appendingPathComponent("picks.json")
        guard case .missing = StoreFile.read(url) else { Issue.record("no file is missing"); return }
        try Data().write(to: url)
        #expect(StoreFile.read(url).value == Data(), "an empty file is read, empty: not missing")
        try Data("[1]".utf8).write(to: url)
        #expect(StoreFile.load(url) { try JSONDecoder().decode([Int].self, from: $0) }.value == [1])
    }

    @Test func aFileThatCannotBeReadIsUnreadableNotMissing() throws {
        let folder = try Self.folder()
        defer { Self.clean(folder) }
        let url = folder.appendingPathComponent("picks.json")
        try Data("[1]".utf8).write(to: url)
        try FileManager.default.setAttributes([.posixPermissions: 0o000], ofItemAtPath: url.path)
        if FileManager.default.isReadableFile(atPath: url.path) { return }  // root reads a 000 file: can't be made
        guard case .unreadable = StoreFile.read(url) else { Issue.record("a 000 file is unreadable"); return }
        let found = StoreFile.load(url) { try JSONDecoder().decode([Int].self, from: $0) }
        #expect(!found.writable)
    }

    @Test func anUndecodableFileIsSetAsideWithItsBytes() throws {
        let folder = try Self.folder()
        defer { Self.clean(folder) }
        let url = folder.appendingPathComponent("picks.json")
        let bytes = Data("[1, 2".utf8)
        try bytes.write(to: url)
        guard case .undecodable = StoreFile.load(url, { try JSONDecoder().decode([Int].self, from: $0) }) else {
            Issue.record("cut-off JSON is undecodable"); return
        }
        let aside = try #require(StoreFile.setAside(url, now: Date(timeIntervalSince1970: 0)))
        #expect(!FileManager.default.fileExists(atPath: url.path))
        #expect(try Data(contentsOf: folder.appendingPathComponent(aside)) == bytes)
        // A second one at the same time gets a name of its own: the first is never written over.
        try bytes.write(to: url)
        let second = try #require(StoreFile.setAside(url, now: Date(timeIntervalSince1970: 0)))
        #expect(second != aside)
    }

    @Test func aFileInAFolderThatCannotBeSearchedIsUnreadableNotMissing() throws {
        let folder = try Self.folder()
        defer { Self.clean(folder) }
        let url = folder.appendingPathComponent("picks.json")
        try Data("[1]".utf8).write(to: url)
        try FileManager.default.setAttributes([.posixPermissions: 0o000], ofItemAtPath: folder.path)
        if FileManager.default.isReadableFile(atPath: url.path) { return }  // root searches a 000 folder: can't be made
        guard case .unreadable = StoreFile.read(url) else { Issue.record("a file behind a 000 folder is unreadable"); return }
        guard case .missing = StoreFile.read(folder.appendingPathComponent("none/picks.json")) else { return }
        Issue.record("a file in a folder that can't be searched can't be told missing")
    }

    @Test func aDamagedAutocompleteValueIsKeptOnceUnderAKeyNamedByWhatItHolds() {
        let defaults = MemoryKeyValueStore()
        let bytes = Data(#"{"asked":4"#.utf8)
        defaults.set(bytes, forKey: AutocompleteStore.metricsKey)
        let aside = AutocompleteStore.asideKey(AutocompleteStore.metricsKey, bytes)
        var held = Set<String>()
        #expect(AutocompleteStore.kept(Autocomplete.Metrics.self, AutocompleteStore.metricsKey, in: defaults, held: &held) == nil)
        #expect(defaults.data(forKey: aside) == bytes)
        // Found again at the next launch: the same key, nothing more.
        #expect(AutocompleteStore.kept(Autocomplete.Metrics.self, AutocompleteStore.metricsKey, in: defaults, held: &held) == nil)
        #expect(defaults.data(forKey: aside) == bytes)
        // Another value never shares a key with it.
        #expect(AutocompleteStore.asideKey(AutocompleteStore.metricsKey, Data(#"{"asked":5"#.utf8)) != aside)
        // A value of another type is kept as it was.
        defaults.set("not data", forKey: AutocompleteStore.learningKey)
        #expect(AutocompleteStore.kept(Autocomplete.Learning.self, AutocompleteStore.learningKey, in: defaults, held: &held) == nil)
        let textAside = AutocompleteStore.asideKey(AutocompleteStore.learningKey, Data("not data".utf8))
        #expect(defaults.string(forKey: textAside) == "not data")
        #expect(held.isEmpty, "every copy read back: nothing held")
    }
}

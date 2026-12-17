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

    @Test func anAutocompleteValueThatDoesNotDecodeIsKeptUnderAKeyOfItsOwn() {
        let defaults = MemoryKeyValueStore()
        let bytes = Data(#"{"asked":4"#.utf8)
        defaults.set(bytes, forKey: AutocompleteStore.metricsKey)
        let now = Date(timeIntervalSince1970: 1_000)
        #expect(AutocompleteStore.kept(Autocomplete.Metrics.self, AutocompleteStore.metricsKey, in: defaults, now: now) == nil)
        #expect(AutocompleteStore.kept(Autocomplete.Metrics.self, AutocompleteStore.metricsKey, in: defaults, now: now) == nil)
        #expect(defaults.data(forKey: "\(AutocompleteStore.metricsKey).unreadable-1000") == bytes)
        #expect(defaults.data(forKey: "\(AutocompleteStore.metricsKey).unreadable-1000-2") == bytes, "the second, beside the first")
    }
}

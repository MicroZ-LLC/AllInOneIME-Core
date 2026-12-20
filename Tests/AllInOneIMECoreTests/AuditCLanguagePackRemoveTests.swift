import AllInOneIMETestSupport
import Foundation
import Testing
@testable import AllInOneIMECore

@Suite(.serialized)
struct AuditCLanguagePackRemoveTests {
    let root = TestScratch.temporary("auditc-packs-\(UUID().uuidString)", isDirectory: true)
    var store: LanguagePackStore { LanguagePackStore(directory: root.appendingPathComponent("packs", isDirectory: true)) }

    func install(_ store: LanguagePackStore, folders: Int = 100, perFolder: Int = 200) throws {
        let pack = LanguagePack.chinesePinyin, folder = store.folder(pack)
        let fm = FileManager.default
        try fm.createDirectory(at: folder.appendingPathComponent("build"), withIntermediateDirectories: true)
        try Data(#"{"id":"zh-pinyin","version":"1.0.0"}"#.utf8).write(to: folder.appendingPathComponent("pack.json"))
        try Data("config_version: 1".utf8).write(to: folder.appendingPathComponent("default.yaml"))
        try Data("schema: {}".utf8).write(to: folder.appendingPathComponent("rime_ice.schema.yaml"))
        try Data("table".utf8).write(to: folder.appendingPathComponent("build/rime_ice.table.bin"))
        try JSONEncoder().encode(LanguagePackRecord(id: pack.id, version: "1.0.0", source: .library))
            .write(to: folder.appendingPathComponent("install.json"))
        let made = Locked(initialState: 0)
        DispatchQueue.concurrentPerform(iterations: folders) { index in
            let files = FileManager.default
            let dictionaries = folder.appendingPathComponent("cn_dicts/\(index)", isDirectory: true)
            guard (try? files.createDirectory(at: dictionaries, withIntermediateDirectories: true)) != nil else { return }
            var count = 0
            for file in 0..<perFolder {
                if files.createFile(atPath: dictionaries.appendingPathComponent("\(file).dict.yaml").path, contents: nil) { count += 1 }
            }
            made.withLock { $0 += count }
        }
        try #require(made.withLock { $0 } == folders * perFolder, "the pack's files weren't all made")
    }

    func leftovers(_ store: LanguagePackStore) -> [String] {
        let names = (try? FileManager.default.contentsOfDirectory(atPath: store.directory.path)) ?? []
        return names.filter { $0 == LanguagePack.chinesePinyin.id || $0.hasPrefix(".\(LanguagePack.chinesePinyin.id).") }
    }

    func goes(_ store: LanguagePackStore, within seconds: TimeInterval) -> Bool {
        let deadline = Date().addingTimeInterval(seconds)
        while Date() < deadline {
            if leftovers(store).isEmpty { return true }
            Thread.sleep(forTimeInterval: 0.05)
        }
        return leftovers(store).isEmpty
    }

    @Test func removeReturnsOnceThePackIsRenamedAwayAndItsFilesGoAfter() throws {
        defer { try? FileManager.default.removeItem(at: root) }
        let store = self.store
        try install(store)
        try #require(store.installed(.chinesePinyin) != nil)

        let start = Date()
        try store.remove(.chinesePinyin)
        let took = Date().timeIntervalSince(start)
        #expect(took < 0.3, "remove took \(String(format: "%.2f", took)) s: it deleted the pack's 20,000 files before returning")
        #expect(store.installed(.chinesePinyin) == nil)
        #expect(!FileManager.default.fileExists(atPath: store.folder(.chinesePinyin).path))
        #expect(goes(store, within: 20), "left: \(leftovers(store))")
    }

    @Test func aPackInstalledAgainWhileTheOldOneIsDeletedStays() throws {
        defer { try? FileManager.default.removeItem(at: root) }
        let store = self.store
        try install(store)
        try store.remove(.chinesePinyin)
        try install(store, folders: 2, perFolder: 10)
        let renamed = leftovers(store).filter { $0 != LanguagePack.chinesePinyin.id }
        let deadline = Date().addingTimeInterval(20)
        while Date() < deadline, !leftovers(store).filter({ renamed.contains($0) }).isEmpty {
            Thread.sleep(forTimeInterval: 0.05)
        }
        #expect(leftovers(store) == [LanguagePack.chinesePinyin.id], "left: \(leftovers(store))")
        #expect(store.installed(.chinesePinyin) != nil)
        let files = (try? FileManager.default.contentsOfDirectory(atPath: store.folder(.chinesePinyin).appendingPathComponent("cn_dicts/1").path)) ?? []
        #expect(files.count == 10)
    }
}

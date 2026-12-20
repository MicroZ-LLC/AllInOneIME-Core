import AllInOneIMETestSupport
import Foundation
import Testing
@testable import AllInOneIMECore

struct SwapRecoveryTests {
    let folder: URL

    init() throws {
        folder = TestScratch.temporary("swap-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
    }

    func folderHolding(_ name: String, _ text: String) throws -> URL {
        let url = folder.appendingPathComponent(name, isDirectory: true)
        try FileManager.default.createDirectory(at: url, withIntermediateDirectories: true)
        try Data(text.utf8).write(to: url.appendingPathComponent("marker"))
        return url
    }

    func marker(_ url: URL) -> String? { try? String(contentsOf: url.appendingPathComponent("marker"), encoding: .utf8) }
    var names: [String] { ((try? FileManager.default.contentsOfDirectory(atPath: folder.path)) ?? []).sorted() }

    @Test func theAsideIsHiddenAndNamesWhereItCameFrom() throws {
        defer { try? FileManager.default.removeItem(at: folder) }
        let aside = SystemFileOps.swapAside(for: folder.appendingPathComponent("stock", isDirectory: true))
        #expect(aside.deletingLastPathComponent().standardizedFileURL == folder.standardizedFileURL)
        #expect(aside.lastPathComponent.hasPrefix(".stock.swap-"))
        #expect(SystemFileOps.swappedName(aside.lastPathComponent) == "stock")
        #expect(SystemFileOps.swappedName(".a.b.swap-\(UUID().uuidString)") == "a.b")
        for name in ["stock", ".stock", ".stock.tmp", "stock.swap-\(UUID().uuidString)", "..swap-\(UUID().uuidString)", ".stock.swap-x"] {
            #expect(SystemFileOps.swappedName(name) == nil, "\(name)")
        }
        let trash = SystemFileOps.trashName(for: folder.appendingPathComponent("stock")).lastPathComponent
        #expect(trash.hasPrefix(".stock.trash-") && SystemFileOps.trashedName(trash) == "stock" && SystemFileOps.swappedName(trash) == nil)
        #expect(SystemFileOps.trashedName(aside.lastPathComponent) == nil)
    }

    @Test func pluginsSkipTheAside() throws {
        defer { try? FileManager.default.removeItem(at: folder) }
        let manifest = try JSONEncoder().encode(PluginManifest(name: "stock", version: "1.0.0", type: .prompt, prompt: "Say it"))
        for name in ["stock", SystemFileOps.swapAside(for: folder.appendingPathComponent("stock")).lastPathComponent] {
            try FileManager.default.createDirectory(at: folder.appendingPathComponent(name), withIntermediateDirectories: true)
            try manifest.write(to: folder.appendingPathComponent(name).appendingPathComponent("plugin.json"))
        }
        let (plugins, skipped) = PluginStore.load(from: folder)
        #expect(plugins.map(\.name) == ["stock"] && skipped.isEmpty)
    }

    struct NoGit: GitRunning {
        func run(_ arguments: [String], in directory: URL?) async throws -> GitResult { throw CocoaError(.featureUnsupported) }
    }

    @Test func leftoversKeepTheAside() throws {
        defer { try? FileManager.default.removeItem(at: folder) }
        let aside = SystemFileOps.swapAside(for: folder.appendingPathComponent("tmp-tools")).lastPathComponent
        for name in [aside, ".tmp-1234", ".old-1234", "tmp-tools"] {
            try FileManager.default.createDirectory(at: folder.appendingPathComponent(name), withIntermediateDirectories: true)
        }
        ExtensionSourceManager(root: folder, git: NoGit(), now: { Date.distantFuture }).removeLeftovers(olderThan: 0)
        #expect(names == [aside, "tmp-tools"].sorted())
    }

    #if os(Windows)
    @Test func anInterruptedSwapIsPutRight() throws {
        defer { try? FileManager.default.removeItem(at: folder) }
        _ = try folderHolding(SystemFileOps.swapAside(for: folder.appendingPathComponent("place")).lastPathComponent, "old")
        SystemFileOps().recoverInterruptedSwaps(in: folder)
        #expect(names == ["place"] && marker(folder.appendingPathComponent("place")) == "old")
        _ = try folderHolding(SystemFileOps.swapAside(for: folder.appendingPathComponent("place")).lastPathComponent, "older")
        SystemFileOps().recoverInterruptedSwaps(in: folder)
        #expect(names == ["place"] && marker(folder.appendingPathComponent("place")) == "old")
        _ = try folderHolding(SystemFileOps.swapAside(for: folder.appendingPathComponent("other")).lastPathComponent, "other")
        let new = try folderHolding("new", "new")
        try PluginLibrary.moveIntoPlace(new, folder.appendingPathComponent("place", isDirectory: true))
        #expect(names == ["other", "place"] && marker(folder.appendingPathComponent("other")) == "other")
        #expect(marker(folder.appendingPathComponent("place")) == "new")
        _ = try folderHolding(SystemFileOps.trashName(for: folder.appendingPathComponent("place")).lastPathComponent, "older")
        SystemFileOps().recoverInterruptedSwaps(in: folder)
        #expect(names == ["other", "place"])
    }

    @Test func theFoldersReadersPutItRight() throws {
        defer { try? FileManager.default.removeItem(at: folder) }
        let manifest = try JSONEncoder().encode(PluginManifest(name: "stock", version: "1.0.0", type: .prompt, prompt: "Say it"))
        let aside = try folderHolding(SystemFileOps.swapAside(for: folder.appendingPathComponent("stock")).lastPathComponent, "old")
        try manifest.write(to: aside.appendingPathComponent("plugin.json"))
        #expect(PluginStore.load(from: folder).plugins.map(\.name) == ["stock"] && names == ["stock"])
        let packs = folder.appendingPathComponent("packs", isDirectory: true)
        let store = LanguagePackStore(directory: packs)
        try FileManager.default.createDirectory(at: packs, withIntermediateDirectories: true)
        let packAside = SystemFileOps.swapAside(for: store.folder(.chinesePinyin))
        try FileManager.default.createDirectory(at: packAside, withIntermediateDirectories: true)
        _ = store.installed(.chinesePinyin)
        #expect(FileManager.default.fileExists(atPath: store.folder(.chinesePinyin).path) && !FileManager.default.fileExists(atPath: packAside.path))
        let sources = folder.appendingPathComponent("sources", isDirectory: true)
        let clone = sources.appendingPathComponent("tools-1a2b3c4d", isDirectory: true)
        let cloneAside = SystemFileOps.swapAside(for: clone)
        try FileManager.default.createDirectory(at: cloneAside, withIntermediateDirectories: true)
        _ = ExtensionSources.loadFolders(Config.default, found: [], statuses: [:], root: sources)
        #expect(FileManager.default.fileExists(atPath: clone.path) && !FileManager.default.fileExists(atPath: cloneAside.path))
    }

    @Test func aFolderHeldOpenIsInUse() throws {
        defer { try? FileManager.default.removeItem(at: folder) }
        let place = try folderHolding("place", "old"), new = try folderHolding("new", "new")
        let held = try FileHandle(forReadingFrom: place.appendingPathComponent("marker"))
        let start = Date()
        let error = #expect(throws: FileInUseError.self) { try SystemFileOps().swap(new, into: place, exists: true) }
        #expect(error?.path == place.path && [5, 32].contains(error?.code))
        #expect(Date().timeIntervalSince(start) >= 1.2)
        #expect(names == ["new", "place"] && marker(place) == "old" && marker(new) == "new")
        DispatchQueue.global().asyncAfter(deadline: .now() + 0.3) { try? held.close() }
        try SystemFileOps().swap(new, into: place, exists: true)
        #expect(names == ["new", "place"] && marker(place) == "new" && marker(new) == "old")
    }
    #else
    @Test func recoveryIsNothingWhereASwapIsOneStep() throws {
        defer { try? FileManager.default.removeItem(at: folder) }
        let aside = try folderHolding(SystemFileOps.swapAside(for: folder.appendingPathComponent("place")).lastPathComponent, "old")
        SystemFileOps().recoverInterruptedSwaps(in: folder)
        #expect(names == [aside.lastPathComponent])
    }
    #endif
}

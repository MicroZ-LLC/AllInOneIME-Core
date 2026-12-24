#if !os(Windows)
import AllInOneIMETestSupport
import Foundation
import Testing
@testable import AllInOneIMECore

@Suite(.serialized)
struct Round9LinkedConfigDatesTests {
    static var fm: FileManager { .default }
    static let t0 = SyncRig.t0
    static func t(_ minutes: Double) -> Date { t0.addingTimeInterval(minutes * 60) }

    enum Layout: String, CaseIterable, Sendable, CustomTestStringConvertible {
        case linked, plain
        var testDescription: String { rawValue }
    }

    enum Change: String, CaseIterable, Sendable, CustomTestStringConvertible {
        case configChange
        case plainWrite
        var testDescription: String { rawValue }
    }

    static func root(_ name: String) throws -> URL {
        let url = TestScratch.temporary("round9-dates-\(name)-\(UUID().uuidString)", isDirectory: true)
        try fm.createDirectory(at: url, withIntermediateDirectories: true)
        return url
    }

    @discardableResult
    static func link(_ url: URL) throws -> URL {
        let folder = url.deletingLastPathComponent().appendingPathComponent("dotfiles", isDirectory: true)
        try fm.createDirectory(at: folder, withIntermediateDirectories: true)
        let target = folder.appendingPathComponent(url.lastPathComponent)
        try fm.moveItem(at: url, to: target)
        try fm.createSymbolicLink(atPath: url.path, withDestinationPath: "dotfiles/\(url.lastPathComponent)")
        return target
    }

    static func linkDestination(_ url: URL) -> String? { try? fm.destinationOfSymbolicLink(atPath: url.path) }

    static func touch(_ url: URL, at date: Date) throws {
        try fm.setAttributes([.modificationDate: date], ofItemAtPath: url.path)
    }

    static func date(_ url: URL) -> Date? { (try? fm.attributesOfItem(atPath: url.path))?[.modificationDate] as? Date }

    static func config(_ layout: Layout, _ name: String) throws -> (url: URL, file: URL) {
        let url = try root(name).appendingPathComponent("config.json")
        try Config.default.write(to: url)
        try touch(url, at: t(-60))
        let file = layout == .linked ? try link(url) : url
        return (url, file)
    }

    static func changing(_ change: Change, _ url: URL, file: URL) throws {
        switch change {
        case .configChange:
            try Config.change(at: url) { $0.typeOut = true }
        case .plainWrite:
            var config = try Config.load(from: file)
            let before = date(file) ?? t(-60)
            config.typeOut = true
            try JSONEncoder().encode(config).write(to: file)
            try touch(file, at: before.addingTimeInterval(60))
        }
    }

    @Test(arguments: Layout.allCases, Change.allCases)
    func settingsShowsAChangeOfTheConfigFile(_ layout: Layout, _ change: Change) throws {
        let (url, file) = try Self.config(layout, "store-\(layout.rawValue)-\(change.rawValue)")
        let store = SettingsStore(configURL: url)
        try #require(store.canSave && !store.config.typeOut, "setup: Settings didn't open the config (\(String(describing: store.loadError)))")

        try Self.changing(change, url, file: file)
        try #require(try Config.load(from: url).typeOut, "setup: the change isn't in the file")

        store.reloadIfChanged()
        #expect(store.config.typeOut, "Settings didn't read the changed \(layout) config again (still typeOut off)")
        if layout == .linked { #expect(Self.linkDestination(url) == "dotfiles/config.json", "config.json is no longer the link") }
    }

    @Test(arguments: Layout.allCases, Change.allCases)
    func aFileReadSeesAChangeOfTheConfigFile(_ layout: Layout, _ change: Change) throws {
        let (url, file) = try Self.config(layout, "fileread-\(layout.rawValue)-\(change.rawValue)")
        let store = SettingsStore(configURL: url)
        try #require(store.canSave && !store.config.typeOut, "setup: Settings didn't open the config (\(String(describing: store.loadError)))")

        try Self.changing(change, url, file: file)

        let read = SettingsStore.FileRead(url, since: store.fileDate)
        #expect(read != nil, "FileRead saw no change of the \(layout) config")
        if let read { #expect(store.reloadIfChanged(read), "the store didn't take the read") }
        #expect(store.config.typeOut, "Settings didn't show the changed \(layout) config (still typeOut off)")
        if layout == .linked { #expect(Self.linkDestination(url) == "dotfiles/config.json", "config.json is no longer the link") }
    }

    @Test(arguments: Layout.allCases, [false, true])
    func syncStampsAConfigChangeWithItsFilesDate(_ layout: Layout, _ ownWrite: Bool) throws {
        let rig = try SyncRig()
        if ownWrite {
            let b = try rig.mac("B") { $0.candidateLayout = .vertical }
            try #require(b.sync(at: Self.t(-2)).outcome == .synced, "setup: B didn't sync")
        }
        let a = try rig.mac("A")
        let file = layout == .linked ? try Self.link(a.configURL) : a.configURL
        try #require(a.sync(at: Self.t(0)).outcome == .synced, "setup: A didn't sync")
        if ownWrite {
            try #require(try a.config().candidateLayout == .vertical, "setup: A's joining run didn't write iCloud's value")
        }

        var config = try a.config()
        let before = config
        config.typeOut = true
        try AIConfig.writing(config, from: before, keys: AIConfig.changedKeys(before, config), at: a.configURL)
        try Self.touch(file, at: Self.t(5))
        a.sync(at: Self.t(6))

        let data = try Data(contentsOf: rig.folder.url.appendingPathComponent(ICloudSync.settingsFile))
        let entry = try #require(try ICloudSync.RemoteSettings.parse(data).entries["typeOut"], "typeOut didn't go up")
        #expect(entry.value == .bool(true), "iCloud's typeOut isn't A's edit")
        #expect(entry.stamp.modified == Self.t(5),
                "the \(layout) config's change is stamped \(entry.stamp.modified), not its file's date \(Self.t(5)) (ownWrite: \(ownWrite))")
        if layout == .linked { #expect(Self.linkDestination(a.configURL) == "dotfiles/config.json", "config.json is no longer the link") }
    }

    @Test(arguments: Layout.allCases)
    func syncStampsAJargonChangeWithItsFilesDate(_ layout: Layout) throws {
        let rig = try SyncRig()
        let a = try rig.mac("A")
        try Data("抓手：着力点\n".utf8).write(to: a.jargonURL)
        try Self.touch(a.jargonURL, at: Self.t(-30))
        let file = layout == .linked ? try Self.link(a.jargonURL) : a.jargonURL
        try #require(a.sync(at: Self.t(0)).outcome == .synced, "setup: A didn't sync")

        try Data("抓手：着力点\n赋能：帮助\n".utf8).write(to: file)
        try Self.touch(file, at: Self.t(5))
        a.sync(at: Self.t(6))

        #expect(try Data(contentsOf: rig.folder.url.appendingPathComponent(ICloudSync.jargonFile)) == Data("抓手：着力点\n赋能：帮助\n".utf8),
                "the changed list didn't go up")
        let data = try Data(contentsOf: rig.folder.url.appendingPathComponent(ICloudSync.settingsFile))
        let entry = try #require(try ICloudSync.RemoteSettings.parse(data).entries[ICloudSync.jargonKey], "no jargon entry")
        #expect(entry.stamp.modified == Self.t(5), "the \(layout) jargon list's change is stamped \(entry.stamp.modified), not \(Self.t(5))")
        if layout == .linked { #expect(Self.linkDestination(a.jargonURL) == "dotfiles/jargon.txt", "jargon.txt is no longer the link") }
    }
}
#endif

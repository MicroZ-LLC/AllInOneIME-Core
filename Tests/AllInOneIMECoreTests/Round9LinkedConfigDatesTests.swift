// POSIX links only: the dotfiles case (config.json and the jargon list linked into another folder).
#if !os(Windows)
import AllInOneIMETestSupport
import Foundation
import Testing
@testable import AllInOneIMECore

// The review of PR #17 (0.7.9/private-file-modes) at 46c240a0: "A linked config.json is now kept, but its change
// detection reads the link's own date, which never changes". Written by the test author for the implementer (AGENTS.md
// rules 11, 19 and 20). The regression cases fail today; the controls pass.
//
// How it goes today: config.json (or the jargon list) is a link into the user's dotfiles. A write through it
// (`Config.change`, a sync run, Settings' save: `SystemFileOps.writeFollowingLinks`) renames a new file over the target
// in the target's folder; an editor writes the target in place. The link itself is never touched, so its own date never
// changes. The dates that watch these files are read with `FileManager.attributesOfItem(atPath:)`, which does not follow
// a link: `SettingsStore.modificationDate` (`reloadIfChanged()`, `FileRead`) and `ICloudSyncEngine.modificationDate`
// (`configChangeDate`, the jargon date in `run`, `ownConfigWrite`). So Settings never reads a linked config again, and
// sync dates a linked file's change by the link's date: before any change made (an edit then loses to an older one made
// on another Mac), or, after the run's own first write, never (`ownConfigWrite` is the link's fixed date: every later
// change is dated as the run's time).
//
// What these tests ask: the date of a linked config.json or jargon list is its target's. Settings shows a change made
// to the target; sync stamps a change of a linked file with the target's date, as it stamps an unlinked file's. The link
// stays a link.

@Suite(.serialized)
struct Round9LinkedConfigDatesTests {
    static var fm: FileManager { .default }
    static let t0 = SyncRig.t0
    static func t(_ minutes: Double) -> Date { t0.addingTimeInterval(minutes * 60) }

    /// Whether the file is a link into another folder (`dotfiles/<name>`) or a plain file: the control.
    enum Layout: String, CaseIterable, Sendable, CustomTestStringConvertible {
        case linked, plain
        var testDescription: String { rawValue }
    }

    /// How the config file is changed behind Settings' back.
    enum Change: String, CaseIterable, Sendable, CustomTestStringConvertible {
        /// `Config.change`: the input menu, a learned English word (a new file renamed over the target).
        case configChange
        /// An editor writing the target in place, dated a minute after it was.
        case plainWrite
        var testDescription: String { rawValue }
    }

    static func root(_ name: String) throws -> URL {
        let url = TestScratch.temporary("round9-dates-\(name)-\(UUID().uuidString)", isDirectory: true)
        try fm.createDirectory(at: url, withIntermediateDirectories: true)
        return url
    }

    /// Moves the file at `url` into `dotfiles/` beside it (its date kept), and puts a relative link to it at `url`.
    /// The file now there.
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

    /// A config.json (`typeOut` off) dated an hour before `t0`, linked into `dotfiles/` or not. The config's path, and
    /// the file the bytes are in.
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
            try JSONEncoder().encode(config).write(to: file)  // in place: the same file, not renamed over
            try touch(file, at: before.addingTimeInterval(60))
        }
    }

    // MARK: - Settings reads a changed config again

    /// config.json linked into dotfiles (or plain: the control). Settings opens (`typeOut` off); the config is changed
    /// behind its back (`Config.change` through the link, or the target written in place a minute later);
    /// `reloadIfChanged()` shows it. (Fails today for the linked file, both changes: the link's own date never changes,
    /// so the file is never read again and Settings shows `typeOut` off.)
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

    /// As above, with the file read away from the store's thread (`SettingsStore.FileRead`, the Mac's window): the read
    /// sees the change, and the store takes it. (Fails today for the linked file: `FileRead` is nil, "nothing changed".)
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

    // MARK: - Sync dates a linked file's change by the target's date

    /// Mac A's config.json is linked into dotfiles (or plain). With `ownWrite`, A's joining run first writes iCloud's
    /// value of another key into its config (sync's own write, `ownConfigWrite`); without, the run writes nothing. Then
    /// `typeOut` is edited through the link, the target dated t(5); A syncs at t(6). iCloud's `typeOut` is stamped t(5),
    /// the change's time, as for an unlinked config. (Fails today for the linked config: without the own write it is
    /// stamped with the link's own date, from before t0; with it, the link's date is the own write's, the change is
    /// taken for none and stamped t(6), the run's time.)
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

    /// Mac A's jargon list is linked into dotfiles (or plain). A syncs it at t(0); the list is changed (the target
    /// written, dated t(5)); A syncs at t(6). iCloud's jargon entry is stamped t(5). (Fails today for the linked list:
    /// stamped with the link's own date, from before t0, so a change made on another Mac before t(5) wins over it.)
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

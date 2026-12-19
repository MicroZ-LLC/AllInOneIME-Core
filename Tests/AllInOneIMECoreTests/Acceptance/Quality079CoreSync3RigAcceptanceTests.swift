import AllInOneIMETestSupport
import Foundation
import Testing
@testable import AllInOneIMECore

// Shared rig of the 0.7.9 core-sync3 acceptance tests (the fix round of the independent review of
// MicroZ-LLC/AllInOneIME-Core#30 at 8d3d866). Written by an independent test author; the implementer may not edit them.
//
// The rig is `SyncedPair`'s (alpha, beta, gamma on both Macs). A "view one upload behind" is made as in
// `Quality079CoreSync2MovedMacAcceptanceTests`: copy the shared folder, let the other Mac upload, put the copy back, so the
// Mac that runs next reads what it would have read before that upload reached it (iCloud lag). Nothing here touches
// iCloud, the user's config or the network.

/// Snapshots of the shared "iCloud Drive" folder and the notes the scenarios share.
struct Sync3Rig {
    let p: SyncedPair
    private var snapshots: [String: URL] = [:]

    init(_ name: String) throws {
        p = SyncedPair(.commands, name)
        try #require(p.ready, "setup: \(p.report)")
    }

    /// Copies the drive's folder away under `name`.
    mutating func snapshot(_ name: String) {
        let url = p.world.root.appendingPathComponent("snapshot-" + name)
        probeCopyDrive(p.drive, url)
        snapshots[name] = url
    }

    /// Puts the copy back: whatever was uploaded since is gone from the folder (each Mac's own state keeps it).
    func restore(_ name: String) throws {
        let url = try #require(snapshots[name], "setup: a snapshot called \(name)")
        probeCopyDrive(url, p.drive)
    }

    /// The text of settings.json in the shared folder (what iCloud holds).
    var settingsText: String {
        let folder = p.drive.appendingPathComponent("AllInOneIME")
        let files = ((try? FileManager.default.contentsOfDirectory(atPath: folder.path)) ?? []).filter { $0.hasPrefix("settings") }
        return files.compactMap { try? String(contentsOf: folder.appendingPathComponent($0), encoding: .utf8) }.joined()
    }

    /// A adds `item` and syncs (the run puts it up); fails the test setup when it doesn't.
    @discardableResult
    func aAdds(_ item: String, edit: Double, sync: Double) throws -> ICloudSyncEngine.Report {
        p.a.edit(at: pt(edit)) { $0.customCommands.append(probeCommand(item)) }
        let run = p.a.sync(at: pt(sync))
        try #require(run.uploaded.contains(ICloudSync.commandsKey), "setup: A's run put \(item) up (\(run.uploaded))")
        return run
    }

    /// The common first uploads: A adds delta and syncs at 11 (upload #1), B takes it at 12, A runs again at 13 (iCloud
    /// shows A's own entry: its marker stands).
    func deltaTakenByB() throws {
        try aAdds("delta", edit: 10, sync: 11)
        p.b.sync(at: pt(12))
        try #require(p.b.commands.contains("delta"), "setup: B took delta (\(p.report))")
        p.a.sync(at: pt(13))
    }

    /// B removes `item` at `edit` and syncs at `sync`: its write goes over whatever the folder holds.
    func bRemoves(_ item: String, edit: Double, sync: Double) throws {
        p.b.edit(at: pt(edit)) { $0.customCommands.removeAll { $0.name == item } }
        let run = p.b.sync(at: pt(sync))
        try #require(run.uploaded.contains(ICloudSync.commandsKey), "setup: B's run put its removal up (\(run.uploaded))")
    }

    /// The `#...` bookkeeping keys of the list in `mac`'s record (the overwrite marker and whatever the fix keeps).
    func bookkeeping(_ mac: ProbeMac) -> [String] {
        mac.state.entries.keys.filter { $0.hasPrefix(ICloudSync.commandsKey + "#") }.sorted()
    }

    /// Two runs of A and B at `minute`, `minute + 1`: neither uploads anything (the state has settled).
    func expectQuiet(from minute: Double, _ what: String = "terminated") {
        let (a, b) = (p.a.sync(at: pt(minute)), p.b.sync(at: pt(minute + 1)))
        expectProbe(a.uploaded.isEmpty && b.uploaded.isEmpty, "\(what): one more A and B run upload nothing (A: \(a.uploaded), B: \(b.uploaded))")
    }

    /// A, B, A, B, from `minute` on (one minute apart).
    func abab(from minute: Double) {
        p.a.sync(at: pt(minute)); p.b.sync(at: pt(minute + 1)); p.a.sync(at: pt(minute + 2)); p.b.sync(at: pt(minute + 3))
    }

    func expectBoth(_ items: [String], _ what: String) {
        for item in items { expectProbe(p.both(item), "\(item) on both Macs \(what) (\(p.report))") }
    }
}

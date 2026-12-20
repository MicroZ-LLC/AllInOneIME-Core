import AllInOneIMETestSupport
import Foundation
import Testing
@testable import AllInOneIMECore

struct Sync3Rig {
    let p: SyncedPair
    private var snapshots: [String: URL] = [:]

    init(_ name: String) throws {
        p = SyncedPair(.commands, name)
        try #require(p.ready, "setup: \(p.report)")
    }

    mutating func snapshot(_ name: String) {
        let url = p.world.root.appendingPathComponent("snapshot-" + name)
        probeCopyDrive(p.drive, url)
        snapshots[name] = url
    }

    func restore(_ name: String) throws {
        let url = try #require(snapshots[name], "setup: a snapshot called \(name)")
        probeCopyDrive(url, p.drive)
    }

    var settingsText: String {
        let folder = p.drive.appendingPathComponent("AllInOneIME")
        let files = ((try? FileManager.default.contentsOfDirectory(atPath: folder.path)) ?? []).filter { $0.hasPrefix("settings") }
        return files.compactMap { try? String(contentsOf: folder.appendingPathComponent($0), encoding: .utf8) }.joined()
    }

    @discardableResult
    func aAdds(_ item: String, edit: Double, sync: Double) throws -> ICloudSyncEngine.Report {
        p.a.edit(at: pt(edit)) { $0.customCommands.append(probeCommand(item)) }
        let run = p.a.sync(at: pt(sync))
        try #require(run.uploaded.contains(ICloudSync.commandsKey), "setup: A's run put \(item) up (\(run.uploaded))")
        return run
    }

    func deltaTakenByB() throws {
        try aAdds("delta", edit: 10, sync: 11)
        p.b.sync(at: pt(12))
        try #require(p.b.commands.contains("delta"), "setup: B took delta (\(p.report))")
        p.a.sync(at: pt(13))
    }

    func bRemoves(_ item: String, edit: Double, sync: Double) throws {
        p.b.edit(at: pt(edit)) { $0.customCommands.removeAll { $0.name == item } }
        let run = p.b.sync(at: pt(sync))
        try #require(run.uploaded.contains(ICloudSync.commandsKey), "setup: B's run put its removal up (\(run.uploaded))")
    }

    func bookkeeping(_ mac: ProbeMac) -> [String] {
        mac.state.entries.keys.filter { $0.hasPrefix(ICloudSync.commandsKey + "#") }.sorted()
    }

    func expectQuiet(from minute: Double, _ what: String = "terminated") {
        let (a, b) = (p.a.sync(at: pt(minute)), p.b.sync(at: pt(minute + 1)))
        expectProbe(a.uploaded.isEmpty && b.uploaded.isEmpty, "\(what): one more A and B run upload nothing (A: \(a.uploaded), B: \(b.uploaded))")
    }

    func abab(from minute: Double) {
        p.a.sync(at: pt(minute)); p.b.sync(at: pt(minute + 1)); p.a.sync(at: pt(minute + 2)); p.b.sync(at: pt(minute + 3))
    }

    func expectBoth(_ items: [String], _ what: String) {
        for item in items { expectProbe(p.both(item), "\(item) on both Macs \(what) (\(p.report))") }
    }
}

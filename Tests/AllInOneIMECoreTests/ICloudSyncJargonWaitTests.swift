import Foundation
import Testing
@testable import AllInOneIMECore

/// The custom commands of a Mac whose jargon list waited when it joined (`ICloudSyncEngine.planJoinedCommands`): once
/// joined they sync as a joined category's values do, and not at all while the category is switched off.
@Suite(.serialized)
struct ICloudSyncJargonWaitTests {
    /// A joined with its jargon list unreadable, B's command "shared" arrived; the list stays unreadable.
    static func partlyJoined(_ world: ProbeWorld, _ name: String) throws -> (a: ProbeMac, b: ProbeMac) {
        let drive = world.drive(name)
        let b = ProbeMac("wait-B", in: world, drive: drive) { $0.customCommands = [probeCommand("shared")] }
        b.jargon("from-B\n", at: pt(0))
        b.sync(at: pt(1))
        let a = ProbeMac("wait-A", in: world, drive: drive)
        let jargon = a.dir.appendingPathComponent("jargon.txt")
        try Data("mine-on-A\n".utf8).write(to: jargon)
        try FileManager.default.setAttributes([.posixPermissions: 0o000], ofItemAtPath: jargon.path)
        a.sync(at: pt(2))
        #expect(a.commands == ["shared"] && !a.state.joined.contains(.jargon), "setup: \(a.commands)")
        return (a, b)
    }

    static func prompt(_ mac: ProbeMac, _ name: String) -> String? {
        mac.config.customCommands.first { $0.name == name }?.prompt
    }

    @Test(.enabled(if: Quality079Permissions.hold, "this process reads a 000 file (root): the case can't be made"))
    func aLocalEditAndADeletionAfterAPartlyJoinedRunWinAsNormal() throws {
        let world = ProbeWorld()
        let (a, b) = try Self.partlyJoined(world, "wait-edit")
        defer { Quality079StoresAcceptanceTests.Place.allowAll(in: a.dir) }
        a.edit(at: pt(3)) { $0.customCommands[0].prompt = "edited on A" }
        a.sync(at: pt(4)); b.sync(at: pt(5)); a.sync(at: pt(6))
        #expect(Self.prompt(a, "shared") == "edited on A" && Self.prompt(b, "shared") == "edited on A",
                "A \(String(describing: Self.prompt(a, "shared"))), B \(String(describing: Self.prompt(b, "shared")))")
        a.edit(at: pt(7)) { $0.customCommands = [] }
        a.sync(at: pt(8)); b.sync(at: pt(9)); a.sync(at: pt(10))
        #expect(a.commands.isEmpty && b.commands.isEmpty, "A \(a.commands), B \(b.commands)")
    }

    @Test(.enabled(if: Quality079Permissions.hold, "this process reads a 000 file (root): the case can't be made"))
    func commandsOfAPartlyJoinedCategorySwitchedOffAreNotSynced() throws {
        let world = ProbeWorld()
        let (a, b) = try Self.partlyJoined(world, "wait-off")
        defer { Quality079StoresAcceptanceTests.Place.allowAll(in: a.dir) }
        a.edit(at: pt(3)) {
            $0.iCloudSync.jargon = false
            $0.customCommands[0].prompt = "edited on A while off"
        }
        // Nothing goes out: iCloud's commands are still B's entry (no deletion or edit stamped by A).
        let icloud = { () throws -> ICloudSync.Entry? in
            let data = try Data(contentsOf: a.engine.folder.url.appendingPathComponent(ICloudSync.settingsFile))
            return try ICloudSync.RemoteSettings.parse(data).entries[ICloudSync.commandsKey]
        }
        let before = try icloud()
        a.sync(at: pt(4))
        #expect(try icloud() == before, "A put its commands up while their switch was off")
        // Nothing comes in: B's newer change doesn't replace A's list.
        b.edit(at: pt(5)) { $0.customCommands.append(probeCommand("new on B")) }
        b.sync(at: pt(6))
        let report = a.sync(at: pt(7))
        #expect(a.commands == ["shared"] && Self.prompt(a, "shared") == "edited on A while off", "A: \(a.commands) (\(report.outcome))")
    }
}

import AllInOneIMETestSupport
import Foundation
import Testing
@testable import AllInOneIMECore

@Suite
struct SyncRefusedMergeAcceptanceTests {
    private static let key = ICloudSync.commandsKey

    private enum Repair: String, CaseIterable, Sendable { case renamed, removed }

    private func expectHeld(_ p: SyncedPair, _ mac: ProbeMac, _ want: [String], _ what: String) {
        expectProbe(p.items(mac).sorted() == want.sorted(), "\(what): \(mac.name) holds \(want.sorted()) (\(p.report))")
    }

    @Test(arguments: [8.0, 12], Repair.allCases)
    private func aMergeRefusedForAnInvalidLocalCommandCostsNothingUntilItIsRepaired(_ changedAt: Double, _ repair: Repair) throws {
        for otherUploadsAgain in [false, true] {
            let what = "A's change at \(changedAt), B's at 10, \(repair.rawValue)\(otherUploadsAgain ? ", B uploads twice" : "")"
            let p = SyncedPair(.commands, "refused-merge")
            try #require(p.ready, "setup: \(p.report)")
            p.b.edit(at: pt(10)) { $0.customCommands.append(probeCommand("bravo")) }
            p.b.sync(at: pt(10.5))
            p.a.edit(at: pt(changedAt)) { $0.customCommands += [probeCommand("mineone"), probeCommand("bad1")] }
            let mine = ["alpha", "beta", "gamma", "mineone", "bad1"]
            try #require(p.items(p.a).sorted() == mine.sorted(), "setup \(what): \(p.report)")
            for run in 0..<6 {
                if run == 3 {
                    guard otherUploadsAgain else { break }
                    p.b.edit(at: pt(16)) { $0.customCommands.append(probeCommand("echo")) }
                    p.b.sync(at: pt(16.5))
                }
                let before = try Data(contentsOf: p.settingsURL)
                let report = p.a.sync(at: pt(13 + Double(run) + (run < 3 ? 0 : 4)))
                expectHeld(p, p.a, mine, "\(what), run \(run + 1)")
                expectProbe(report.refused[Self.key] != nil, "\(what), run \(run + 1): the problem shows (\(report.refused))")
                expectProbe((report.rejected[Self.key] != nil) == (run % 3 == 0), "\(what), run \(run + 1): new only once (\(report.rejected))")
                expectProbe(!report.uploaded.contains(Self.key), "\(what), run \(run + 1): not uploaded (\(report.uploaded))")
                expectProbe(try Data(contentsOf: p.settingsURL) == before, "\(what), run \(run + 1): settings.json is untouched")
            }
            p.a.edit(at: pt(25)) { config in
                config.customCommands.removeAll { $0.name == "bad1" }
                if repair == .renamed { config.customCommands.append(probeCommand("badone")) }
            }
            let merging = p.a.sync(at: pt(25.5))
            expectProbe(merging.refused[Self.key] == nil, "\(what): no problem any more (\(merging.refused))")
            p.settle(from: 26)
            let want = ["alpha", "beta", "gamma", "bravo", "mineone"] + (repair == .renamed ? ["badone"] : [])
                + (otherUploadsAgain ? ["echo"] : [])
            for mac in [p.a, p.b] { expectHeld(p, mac, want, "\(what), repaired") }
            SyncDriveText.expectQuietAndEqual(.commands, [p.a, p.b], at: 40, what)
        }
    }

    @Test func aListFromICloudThatWasRefusedIsTakenOnceItIsAcceptable() throws {
        let p = SyncedPair(.commands, "refused-theirs")
        try #require(p.ready, "setup: \(p.report)")
        p.b.edit(at: pt(10)) { config in
            config.customCommands.removeAll { $0.name == "beta" }
            config.customCommands.append(probeCommand("bravo"))
            EditableItem.command.set(&config, "alpha", "edited on B")
        }
        p.b.sync(at: pt(10.5))
        let good = try SyncedPair.object(at: p.settingsURL)
        var bad = good
        guard case var .object(entry)? = good[Self.key], case let .array(commands)? = entry["value"], let first = commands.first
        else { throw CocoaError(.fileReadCorruptFile) }
        entry["value"] = .array(commands + [first])
        bad[Self.key] = .object(entry)
        try SyncedPair.write(bad, to: p.settingsURL)
        for run in 0..<3 {
            let report = p.a.sync(at: pt(12 + Double(run)))
            expectProbe(report.refused[Self.key] != nil, "run \(run + 1): refused (\(report.refused))")
            expectHeld(p, p.a, ["alpha", "beta", "gamma"], "run \(run + 1)")
        }
        try SyncedPair.write(good, to: p.settingsURL)
        let report = p.a.sync(at: pt(20))
        expectProbe(report.refused[Self.key] == nil, "acceptable now (\(report.refused))")
        expectHeld(p, p.a, ["alpha", "gamma", "bravo"], "acceptable now")
        expectProbe(EditableItem.command.read(p.a.config, "alpha") == "edited on B", "B's edit arrived")
        p.settle(from: 21)
        for mac in [p.a, p.b] { expectHeld(p, mac, ["alpha", "gamma", "bravo"], "in the end") }
        SyncDriveText.expectQuietAndEqual(.commands, [p.a, p.b], at: 40, "a refused list, then taken")
    }
}

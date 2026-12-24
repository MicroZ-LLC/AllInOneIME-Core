import AllInOneIMETestSupport
import Foundation
import Testing
@testable import AllInOneIMECore

@Suite(.serialized)
struct SyncListMergeRound5ReorderAcceptanceTests {
    static let moved = ["beta", "alpha", "gamma"]

    static func moveBetaFirst(_ c: inout Config) {
        c.customCommands = moved.compactMap { name in c.customCommands.first { $0.name == name } }
    }

    static func editBeta(_ c: inout Config) {
        c.customCommands.update("beta") { $0.prompt = "edited on A" }
    }

    static func editAndReorder(_ name: String, editAt: Double, reorderAt: Double, editSyncsFirst: Bool) throws -> (held: Bool, report: String) {
        let p = SyncedPair(.commands, name)
        try #require(p.items(p.a) == ["alpha", "beta", "gamma"] && p.items(p.b) == ["alpha", "beta", "gamma"], "setup: \(p.report)")
        p.a.edit(at: pt(editAt), editBeta)
        p.b.edit(at: pt(reorderAt), moveBetaFirst)
        let last = max(editAt, reorderAt)
        if editSyncsFirst {
            p.a.sync(at: pt(last + 0.5))
            p.b.sync(at: pt(last + 1))
        } else {
            p.b.sync(at: pt(last + 0.5))
            p.a.sync(at: pt(last + 1))
        }
        p.settle(from: last + 2)
        let prompts = [p.a, p.b].map { "\($0.name): beta \($0.command("beta")?.prompt ?? "-")" }.joined(separator: ", ")
        let held = [p.a, p.b].allSatisfy { p.items($0) == moved && $0.command("beta")?.prompt == "edited on A" }
        return (held, "\(p.report); \(prompts)")
    }

    @Test(arguments: [true, false])
    func aReorderNewerThanAnEditOfTheCommandItMovesKeepsBoth(_ editSyncsFirst: Bool) throws {
        let (held, report) = try Self.editAndReorder("r5-reorderNewer-\(editSyncsFirst)", editAt: 10, reorderAt: 11, editSyncsFirst: editSyncsFirst)
        expectProbe(held, "A's edit of beta at 10, B's move of beta first at 11, \(editSyncsFirst ? "A" : "B") syncs first: "
                        + "\(Self.moved) with A's beta on both Macs (\(report))")
    }

    @Test(arguments: [true, false])
    func aReorderOlderThanAnEditOfTheCommandItMovesKeepsBoth(_ editSyncsFirst: Bool) throws {
        let (held, report) = try Self.editAndReorder("r5-reorderOlder-\(editSyncsFirst)", editAt: 11, reorderAt: 10, editSyncsFirst: editSyncsFirst)
        expectProbe(held, "B's move of beta first at 10, A's edit of beta at 11, \(editSyncsFirst ? "A" : "B") syncs first: "
                        + "\(Self.moved) with A's beta on both Macs (\(report))")
    }
}

import AllInOneIMETestSupport
import Foundation
import Testing
@testable import AllInOneIMECore

extension ProbeMac {
    @discardableResult
    func sync(at: Date, meanwhile: @escaping () -> Void) -> Bool {
        var e = engine
        e.now = { at }
        var went = false
        let write = e.writeConfig
        e.writeConfig = { config, old, keys, url in
            if !went {
                went = true
                meanwhile()
            }
            return try write(config, old, keys, url)
        }
        _ = e.run()
        return went
    }
}

@Suite(.serialized)
struct SyncListMergeRound5OverlapAcceptanceTests {
    static func overlappingRuns(_ list: SyncedListKey, aIsNewer: Bool) throws -> SyncedPair {
        let p = SyncedPair(list, "r5-overlap-\(aIsNewer)")
        try #require(p.ready, "setup: \(p.report)")
        p.b.edit(at: pt(9)) { $0.maxTokens = 3000 }
        p.b.sync(at: pt(9))
        p.a.edit(at: pt(aIsNewer ? 10.5 : 10)) { list.add(&$0, list.x) }
        p.b.edit(at: pt(aIsNewer ? 10 : 10.5)) { list.add(&$0, list.y) }
        var bsRun: ICloudSyncEngine.Report?
        let went = p.a.sync(at: pt(11)) {
            var e = p.b.engine
            e.now = { pt(11) }
            bsRun = e.run()
        }
        try #require(went, "setup: B's run went between A's read of settings.json and A's write (A took maxTokens)")
        try #require(bsRun?.uploaded.contains(list.key) == true, "setup: B's run put its list up (\(bsRun?.uploaded ?? []))")
        try #require(p.a.config.maxTokens == 3000, "setup: A's run took B's maxTokens")
        return p
    }

    @Test(arguments: SyncedListKey.all, [true, false])
    func bothMacsChangesHoldWhenTheirRunsReadTheSameSettingsBeforeEitherWrites(_ list: SyncedListKey, _ aIsNewer: Bool) throws {
        let p = try Self.overlappingRuns(list, aIsNewer: aIsNewer)
        p.settle(from: 12)
        let who = "\(list.key), \(aIsNewer ? "A's" : "B's") addition the later, the runs overlapping"
        expectProbe(p.both(list.x), "\(who): A's \(list.x) on both Macs (\(p.report))")
        expectProbe(p.both(list.y), "\(who): B's \(list.y) on both Macs (\(p.report))")
        expectProbe(list.start.allSatisfy(p.both), "\(who): nothing else lost (\(p.report))")
        expectProbe(p.items(p.a) == p.items(p.b), "\(who): the same list on both Macs (\(p.report))")
    }

    @Test func differentSettingsChangedOnEachMacInOverlappingRunsBothHold() throws {
        let p = SyncedPair(.commands, "r5-overlap-scalars")
        try #require(p.ready, "setup: \(p.report)")
        p.b.edit(at: pt(9)) { $0.maxTokens = 3000 }
        p.b.sync(at: pt(9))
        p.a.edit(at: pt(10)) { $0.temperature = 0.7 }
        p.b.edit(at: pt(10.5)) { $0.typeOut = true }
        let went = p.a.sync(at: pt(11)) { p.b.sync(at: pt(11)) }
        try #require(went, "setup: B's run went between A's read and A's write")
        p.settle(from: 12)
        let (a, b) = (p.a.config, p.b.config)
        expectProbe(a.temperature == 0.7 && b.temperature == 0.7, "A's temperature on both Macs (A \(a.temperature ?? -1), B \(b.temperature ?? -1))")
        expectProbe(a.typeOut && b.typeOut, "B's typeOut on both Macs (A \(a.typeOut), B \(b.typeOut))")
        expectProbe(a.maxTokens == 3000 && b.maxTokens == 3000, "B's maxTokens on both Macs (A \(a.maxTokens), B \(b.maxTokens))")
    }
}

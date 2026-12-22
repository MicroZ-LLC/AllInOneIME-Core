import AllInOneIMETestSupport
import Foundation
import Testing
@testable import AllInOneIMECore

private struct FullList: Sendable, CustomTestStringConvertible {
    let list: SyncedListKey
    let full: [String]
    let new: [String]
    var added: [String] = []
    let set: @Sendable (inout Config, [String]) -> Void

    var testDescription: String { list.key }

    static let candidates = FullList(
        list: .removedCandidates, full: (0..<RemovedCandidates.maxCount).map { "词\($0)" }, new: ["鸡虎", "鸭虎", "压机"],
        set: { $0.removedCandidates = Array($1.suffix(RemovedCandidates.maxCount)) })
    static let words = FullList(
        list: .englishWords, full: (0..<EnglishWords.maxWords).map { "word\($0)x" }, new: ["Zorblax", "Quintor", "Vexmir"],
        set: { $0.englishWords = EnglishWords.capped($1, added: $0.addedEnglishWords) })

    static func words(adding count: Int) -> FullList {
        let added = Array(["Brunox", "Grevzan", "Plontik"].prefix(count))
        return FullList(list: words.list, full: added + words.full.dropFirst(count), new: words.new, added: added, set: words.set)
    }
}

private enum Meeting: String, Sendable { case inTurn, uploadOverwritten, otherRemovesToo }

private enum Position: String, Sendable { case oldest, middle, newest }

private struct Refill: Sendable, CustomTestStringConvertible {
    let kind: FullList, meeting: Meeting, position: Position, timed: Bool, additions: Int

    var testDescription: String {
        "\(kind.list.key), \(position.rawValue) removed, \(additions) added, \(meeting.rawValue), \(timed ? "added after the join" : "joined full")"
    }

    static let all = [
        Refill(kind: .candidates, meeting: .inTurn, position: .middle, timed: true, additions: 1),
        Refill(kind: .candidates, meeting: .uploadOverwritten, position: .newest, timed: false, additions: 2),
        Refill(kind: .words, meeting: .inTurn, position: .newest, timed: false, additions: 2),
        Refill(kind: .words, meeting: .inTurn, position: .oldest, timed: true, additions: 1),
        Refill(kind: .words, meeting: .uploadOverwritten, position: .middle, timed: true, additions: 1),
        Refill(kind: .words, meeting: .otherRemovesToo, position: .middle, timed: false, additions: 1),
    ]
}

private struct FullRig {
    let kind: FullList
    let what: String
    let world = ProbeWorld()
    let drive: URL, view: URL
    let a: ProbeMac, b: ProbeMac

    init(_ kind: FullList, timed: Bool, _ what: String) throws {
        self.kind = kind
        self.what = what
        drive = world.drive("full")
        view = world.root.appendingPathComponent("view")
        a = ProbeMac("full-A", in: world, drive: drive) { config in
            config.addedEnglishWords = kind.added
            if !timed { kind.set(&config, kind.full) }
        }
        b = ProbeMac("full-B", in: world, drive: drive)
        if timed {
            SyncDriveText.rounds([a, b], from: 1, count: 1)
            a.edit(at: pt(4)) { kind.set(&$0, kind.full) }
        }
        [a, b, a].enumerated().forEach { $1.sync(at: pt(5 + Double($0))) }
        try #require(items(a) == kind.full && items(b) == kind.full, "setup \(self.what): \(items(a).count) and \(items(b).count)")
        probeCopyDrive(drive, view)
    }

    func items(_ mac: ProbeMac) -> [String] { kind.list.items(mac.config) }

    func upload(removing gone: String?, adding new: [String], afterARunWithoutICloud: Bool = false) throws {
        a.edit(at: pt(10)) { config in
            if let gone {
                config.addedEnglishWords.removeAll { $0 == gone }
                kind.list.remove(&config, gone)
            }
            for item in new { kind.set(&config, kind.list.items(config) + [item]) }
        }
        let count = items(a).count
        try #require(count == kind.full.count - (new.isEmpty ? 1 : 0), "setup \(what): \(count) of \(kind.full.count)")
        if afterARunWithoutICloud {
            a.use(drive: world.root.appendingPathComponent("nowhere/drive"))
            let away = a.sync(at: pt(10.2))
            try #require(away.outcome == .unavailable, "setup \(what): \(away.outcome)")
            a.use(drive: drive)
        }
        let report = a.sync(at: pt(10.5))
        try #require(report.uploaded.contains(kind.list.key), "setup \(what): it is up (\(report.uploaded))")
    }

    var records: Int? { SyncDriveText.removals(kind.list.key, in: drive)?.count }

    func meet(_ meeting: Meeting, alsoGone: String) {
        if meeting == .uploadOverwritten { probeCopyDrive(view, drive) }
        if meeting == .otherRemovesToo { b.edit(at: pt(11)) { kind.list.remove(&$0, alsoGone) } }
        [b, a, b].enumerated().forEach { $1.sync(at: pt(12 + Double($0))) }
    }

    func expect(_ want: [String]) {
        for mac in [a, b] {
            let held = Set(items(mac)), wanted = Set(want)
            expectProbe(held == wanted, "\(what), \(mac.name): back or extra \(held.subtracting(wanted).sorted().prefix(5)), "
                + "lost \(wanted.subtracting(held).sorted().prefix(5)), \(held.count) items")
        }
        expectProbe(items(a) == items(b), "\(what): the same order on both")
        let uploads = [a.sync(at: pt(30)), b.sync(at: pt(31))].map(\.uploaded)
        expectProbe(uploads.allSatisfy(\.isEmpty), "\(what): further syncs upload nothing (\(uploads))")
    }
}

@Suite
struct SyncFullListAcceptanceTests {
    @Test(arguments: SyncCases.some(Refill.all, usually: [Refill.all[2], Refill.all[3], Refill.all[5]]))
    private func anItemRemovedFromAFullListThatIsFilledUpAgainStaysAwayAndPushesNothingOut(_ refill: Refill) throws {
        let kind = refill.kind, count = kind.full.count
        let gone = kind.full[refill.position == .oldest ? 0 : refill.position == .middle ? count / 2 : count - 1]
        let rig = try FullRig(kind, timed: refill.timed, refill.testDescription)
        let new = Array(kind.new.prefix(refill.additions)), alsoGone = kind.full[count / 4]
        try rig.upload(removing: gone, adding: new)
        if refill.position != .oldest {
            expectProbe(rig.records == 1, "\(rig.what): the removal, and only it, is recorded (\(rig.records ?? -1))")
        }
        rig.meet(refill.meeting, alsoGone: alsoGone)
        let left = kind.full.filter { $0 != gone && (refill.meeting != .otherRemovesToo || $0 != alsoGone) }
        rig.expect(Array((left + new).suffix(count)))
    }

    @Test(arguments: SyncCases.some([(1, Meeting.inTurn), (3, .uploadOverwritten)], usually: [(3, .uploadOverwritten)]))
    private func anEntryPushedOutOfAFullListByAnAdditionGetsNoRemovalRecord(_ additions: Int, _ meeting: Meeting) throws {
        let kind = FullList.candidates
        let rig = try FullRig(kind, timed: additions == 1, "\(kind.list.key), \(additions) added, \(meeting.rawValue)")
        let new = Array(kind.new.prefix(additions))
        try rig.upload(removing: nil, adding: new)
        expectProbe(rig.records == 0, "\(rig.what): no removal record (\(rig.records ?? -1))")
        rig.meet(meeting, alsoGone: "")
        rig.expect(Array((kind.full + new).suffix(kind.full.count)))
        expectProbe(rig.records == 0, "\(rig.what): none after the merges (\(rig.records ?? -1))")
    }

    @Test(arguments: SyncCases.some([1, 3], [1, 3], [Meeting.inTurn, .uploadOverwritten], 1))
    private func aLearnedWordPushedOutBehindTheAddedOnesGetsNoRemovalRecord(_ given: (added: Int, learned: Int, meeting: Meeting)) throws {
        let (added, learned, meeting) = given
        let kind = FullList.words(adding: added)
        let rig = try FullRig(kind, timed: meeting == .inTurn, "\(added) added words first, \(learned) learned, \(meeting.rawValue)")
        let new = Array(kind.new.prefix(learned))
        try rig.upload(removing: nil, adding: new)
        expectProbe(rig.records == 0, "\(rig.what): no removal record (\(rig.records ?? -1))")
        rig.meet(meeting, alsoGone: "")
        rig.expect(kind.added + kind.full.dropFirst(added + learned) + new)
        expectProbe(rig.records == 0, "\(rig.what): none after the merges (\(rig.records ?? -1))")
    }

    @Test(arguments: SyncCases.some([(1, 0), (1, 1), (3, 1)], [false, true], [Meeting.inTurn, .uploadOverwritten], 2))
    private func anAddedWordTheUserRemovesFromAFullListIsRecordedAndStaysAway(
        _ given: (words: (added: Int, learned: Int), ranWithoutICloud: Bool, meeting: Meeting)
    ) throws {
        let (words, ranWithoutICloud, meeting) = given
        let kind = FullList.words(adding: words.added), gone = kind.full[0]
        let rig = try FullRig(kind, timed: meeting == .inTurn, "the first of \(words.added) added words removed, \(words.learned) learned, "
            + "\(meeting.rawValue)\(ranWithoutICloud ? ", after a run without iCloud" : "")")
        let new = Array(kind.new.prefix(words.learned))
        try rig.upload(removing: gone, adding: new, afterARunWithoutICloud: ranWithoutICloud)
        expectProbe(rig.records == 1, "\(rig.what): the removal is recorded (\(rig.records ?? -1))")
        rig.meet(meeting, alsoGone: "")
        rig.expect(kind.full.dropFirst() + new)
    }
}

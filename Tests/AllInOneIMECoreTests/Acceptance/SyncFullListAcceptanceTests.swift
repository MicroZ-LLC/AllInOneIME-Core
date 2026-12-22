import AllInOneIMETestSupport
import Foundation
import Testing
@testable import AllInOneIMECore

private struct FullList: Sendable, CustomTestStringConvertible {
    let list: SyncedListKey
    let full: [String]
    let new: [String]
    let set: @Sendable (inout Config, [String]) -> Void

    var testDescription: String { list.key }

    static let candidates = FullList(
        list: .removedCandidates, full: (0..<RemovedCandidates.maxCount).map { "词\($0)" }, new: ["鸡虎", "鸭虎", "压机"],
        set: { $0.removedCandidates = Array($1.suffix(RemovedCandidates.maxCount)) })
    static let words = FullList(
        list: .englishWords, full: (0..<EnglishWords.maxWords).map { "word\($0)x" }, new: ["Zorblax", "Quintor", "Vexmir"],
        set: { $0.englishWords = EnglishWords.capped($1, added: []) })
}

private enum Meeting: String, CaseIterable, Sendable {
    case inTurn, uploadOverwritten, otherRemovesToo

    var cases: [(position: Position, timed: Bool, additions: Int)] {
        switch self {
        case .inTurn: [(.middle, true, 1), (.newest, false, 2), (.oldest, true, 1)]
        case .uploadOverwritten: [(.middle, false, 1), (.newest, true, 2), (.oldest, false, 1)]
        case .otherRemovesToo: [(.middle, true, 1), (.newest, false, 1)]
        }
    }
}

private enum Position: String, Sendable { case oldest, middle, newest }

private struct FullRig {
    let kind: FullList
    let what: String
    let world = ProbeWorld()
    let drive: URL, view: URL
    let a: ProbeMac, b: ProbeMac

    init(_ kind: FullList, timed: Bool, _ what: String) throws {
        self.kind = kind
        self.what = "\(kind.list.key), \(timed ? "added after the join" : "joined full"), \(what)"
        drive = world.drive("full")
        view = world.root.appendingPathComponent("view")
        a = ProbeMac("full-A", in: world, drive: drive) { if !timed { kind.set(&$0, kind.full) } }
        b = ProbeMac("full-B", in: world, drive: drive)
        SyncDriveText.rounds([a, b], from: 1, count: 1)
        if timed { a.edit(at: pt(4)) { kind.set(&$0, kind.full) } }
        SyncDriveText.rounds([a, b], from: 5, count: 2)
        try #require(items(a) == kind.full && items(b) == kind.full, "setup \(self.what): \(items(a).count) and \(items(b).count)")
        probeCopyDrive(drive, view)
    }

    func items(_ mac: ProbeMac) -> [String] { kind.list.items(mac.config) }

    func upload(removing gone: String?, adding new: [String]) throws {
        a.edit(at: pt(10)) { config in
            for item in kind.list.items(config) where item == gone { kind.list.remove(&config, item) }
            for item in new { kind.set(&config, kind.list.items(config) + [item]) }
        }
        try #require(items(a).count == kind.full.count, "setup \(what): still full (\(items(a).count))")
        let report = a.sync(at: pt(10.5))
        try #require(report.uploaded.contains(kind.list.key), "setup \(what): it is up (\(report.uploaded))")
    }

    var records: Int? { SyncDriveText.removals(kind.list.key, in: drive)?.count }

    func meet(_ meeting: Meeting, alsoGone: String) {
        if meeting == .uploadOverwritten { probeCopyDrive(view, drive) }
        if meeting == .otherRemovesToo { b.edit(at: pt(11)) { kind.list.remove(&$0, alsoGone) } }
        SyncDriveText.rounds([b, a], from: 12, count: 2)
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
    @Test(arguments: [FullList.candidates, .words], Meeting.allCases)
    private func anItemRemovedFromAFullListThatIsFilledUpAgainStaysAwayAndPushesNothingOut(
        _ kind: FullList, _ meeting: Meeting
    ) throws {
        let count = kind.full.count
        for (position, timed, additions) in meeting.cases {
            let gone = kind.full[position == .oldest ? 0 : position == .middle ? count / 2 : count - 1]
            let rig = try FullRig(kind, timed: timed, "\(position.rawValue) removed, \(additions) added, \(meeting.rawValue)")
            let new = Array(kind.new.prefix(additions)), alsoGone = kind.full[count / 4]
            try rig.upload(removing: gone, adding: new)
            if position != .oldest {
                expectProbe(rig.records == 1, "\(rig.what): the removal, and only it, is recorded (\(rig.records ?? -1))")
            }
            rig.meet(meeting, alsoGone: alsoGone)
            let left = kind.full.filter { $0 != gone && (meeting != .otherRemovesToo || $0 != alsoGone) }
            rig.expect(Array((left + new).suffix(count)))
        }
    }

    @Test(arguments: [1, 3], [Meeting.inTurn, .uploadOverwritten])
    private func anEntryPushedOutOfAFullListByAnAdditionGetsNoRemovalRecord(_ additions: Int, _ meeting: Meeting) throws {
        let kind = FullList.candidates
        let rig = try FullRig(kind, timed: additions == 1, "\(additions) added, \(meeting.rawValue)")
        let new = Array(kind.new.prefix(additions))
        try rig.upload(removing: nil, adding: new)
        expectProbe(rig.records == 0, "\(rig.what): no removal record (\(rig.records ?? -1))")
        rig.meet(meeting, alsoGone: "")
        rig.expect(Array((kind.full + new).suffix(kind.full.count)))
        expectProbe(rig.records == 0, "\(rig.what): none after the merges (\(rig.records ?? -1))")
    }
}

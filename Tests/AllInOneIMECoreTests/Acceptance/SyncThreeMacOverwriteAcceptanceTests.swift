import AllInOneIMETestSupport
import Foundation
import Testing
@testable import AllInOneIMECore

struct ThreeMacKey: Sendable, CustomTestStringConvertible {
    let list: SyncedListKey
    let third: String

    var testDescription: String { list.key }

    static let commands = ThreeMacKey(list: .commands, third: "foxtrot")
    static let removedCandidates = ThreeMacKey(list: .removedCandidates, third: "午饭吗")
    static let hiddenWords = ThreeMacKey(list: .hiddenWords, third: "Falcon")
    static let englishWords = ThreeMacKey(list: .englishWords, third: "Hublit")
    static let addedEnglishWords = ThreeMacKey(list: .addedEnglishWords, third: "Hublit")
    static let fuzzyPinyin = ThreeMacKey(list: .fuzzyPinyin, third: "an-ang")

    static let outputLanguages: ThreeMacKey = {
        let whole = SyncedListKey.outputLanguages
        let short = SyncedListKey(
            key: whole.key, start: ["en", "zh"], x: "ja", y: "fr", gone: "zh",
            prepare: { $0.outputLanguage = .english; $0.outputLanguages = [.english] },
            items: whole.items, add: whole.add, remove: whole.remove)
        return ThreeMacKey(list: short, third: "de")
    }()

    static let inputLanguages: ThreeMacKey = {
        let whole = SyncedListKey.inputLanguages
        let short = SyncedListKey(
            key: whole.key, start: ["zh", "fr"], x: "ko", y: "hi", gone: "fr",
            prepare: { $0.defaultInput = .chinese; $0.inputLanguages = [.chinese] },
            items: whole.items, add: whole.add, remove: whole.remove)
        return ThreeMacKey(list: short, third: "en")
    }()

    static let fullMatrix: [ThreeMacKey] = [commands, removedCandidates]
    static let reducedMatrix: [ThreeMacKey] = [hiddenWords, outputLanguages, inputLanguages, fuzzyPinyin, englishWords,
                                               addedEnglishWords]
    static let all: [ThreeMacKey] = fullMatrix + reducedMatrix
}

enum ThreeMacName: String, Sendable, CaseIterable {
    case a = "A", b = "B", c = "C"
}

struct OverwriteOrder: Sendable, CustomTestStringConvertible {
    let cTookAsUpload: Bool
    let cSyncsBeforeEditing: Bool
    let bDatedLater: Bool
    let first: ThreeMacName

    var testDescription: String {
        let taken = cTookAsUpload ? "took" : "missed"
        let synced = cSyncsBeforeEditing ? "syncsFirst" : "editsAtOnce"
        let dated = bDatedLater ? "bLater" : "bEarlier"
        return "\(taken)-\(synced)-\(dated)-first\(first.rawValue)"
    }

    static let full: [OverwriteOrder] = {
        var orders: [OverwriteOrder] = []
        for took in [true, false] {
            for syncsFirst in [true, false] {
                for later in [true, false] {
                    for first in ThreeMacName.allCases {
                        orders.append(OverwriteOrder(cTookAsUpload: took, cSyncsBeforeEditing: syncsFirst,
                                                     bDatedLater: later, first: first))
                    }
                }
            }
        }
        return orders
    }()

    static let reduced: [OverwriteOrder] = [
        OverwriteOrder(cTookAsUpload: true, cSyncsBeforeEditing: false, bDatedLater: true, first: .a),
        OverwriteOrder(cTookAsUpload: true, cSyncsBeforeEditing: true, bDatedLater: false, first: .c),
        OverwriteOrder(cTookAsUpload: false, cSyncsBeforeEditing: false, bDatedLater: false, first: .b),
        OverwriteOrder(cTookAsUpload: false, cSyncsBeforeEditing: true, bDatedLater: true, first: .a),
    ]
}

struct DoubleOverwriteOrder: Sendable, CustomTestStringConvertible {
    let syncs: [ThreeMacName]

    var testDescription: String { syncs.map(\.rawValue).joined() }

    static let all: [DoubleOverwriteOrder] = [DoubleOverwriteOrder(syncs: [.a, .c, .b]), DoubleOverwriteOrder(syncs: [.c, .a, .b])]
}

struct EditedItemOrder: Sendable, CustomTestStringConvertible {
    let bDatedLater: Bool
    let first: ThreeMacName

    var testDescription: String { (bDatedLater ? "bLater" : "bEarlier") + "-first" + first.rawValue }

    static let all: [EditedItemOrder] = {
        var orders: [EditedItemOrder] = []
        for later in [true, false] {
            for first in ThreeMacName.allCases {
                orders.append(EditedItemOrder(bDatedLater: later, first: first))
            }
        }
        return orders
    }()
}

private struct ThreeMacRig {
    let p: SyncedPair
    let c: ProbeMac
    let what: String
    private let zero: URL

    var list: SyncedListKey { p.list }
    var macs: [ProbeMac] { [p.a, p.b, c] }

    init(_ list: SyncedListKey, _ scenario: String, _ order: String) throws {
        let name = "three-mac-\(scenario)-\(list.key)-\(order)"
        let pair = SyncedPair(list, name)
        try #require(pair.ready, "setup \(list.key) \(order): \(pair.report)")
        p = pair
        what = "\(list.key), \(scenario), \(order)"
        c = ProbeMac("\(name)-C", in: pair.world, drive: pair.drive) { list.prepare(&$0) }
        c.sync(at: pt(7)); p.a.sync(at: pt(7.5)); p.b.sync(at: pt(8)); c.sync(at: pt(8.5))
        let held = list.items(c.config)
        try #require(list.start.allSatisfy(held.contains), "setup \(list.key) \(order): C holds the start list (\(held))")
        zero = p.world.root.appendingPathComponent("snapshot-zero")
        probeCopyDrive(p.drive, zero)
    }

    func mac(_ name: ThreeMacName) -> ProbeMac {
        switch name {
        case .a: p.a
        case .b: p.b
        case .c: c
        }
    }

    func restoreTheViewBeforeEveryUpload() {
        probeCopyDrive(zero, p.drive)
    }

    func upload(_ mac: ProbeMac, edit: Double, sync: Double, _ change: (inout Config) -> Void) throws {
        mac.edit(at: pt(edit), change)
        let run = mac.sync(at: pt(sync))
        try #require(run.uploaded.contains(list.key), "setup \(what): \(mac.name) put its change up (\(run.uploaded))")
    }

    func take(_ mac: ProbeMac, _ item: String, at minute: Double) throws {
        mac.sync(at: pt(minute))
        let held = list.items(mac.config)
        try #require(held.contains(item), "setup \(what): \(mac.name) took \(item) (\(held))")
    }

    func adding(_ item: String) -> (inout Config) -> Void {
        { list.add(&$0, item) }
    }

    func settle(first: [ThreeMacName], then order: [ThreeMacName] = ThreeMacName.allCases, from minute: Double) {
        var at = minute
        for name in first + order + order + order {
            mac(name).sync(at: pt(at))
            at += 1
        }
    }

    var report: String {
        "A: \(list.items(p.a.config)), B: \(list.items(p.b.config)), C: \(list.items(c.config))"
    }

    func expectSettled(kept: [String], removed: [String] = []) {
        let lists = macs.map { list.items($0.config) }
        for item in kept {
            expectProbe(lists.allSatisfy { $0.contains(item) }, "\(what): \(item) on all three Macs (\(report))")
        }
        for item in removed {
            expectProbe(lists.allSatisfy { !$0.contains(item) }, "\(what): \(item) stays removed on all three Macs (\(report))")
        }
        expectProbe(lists.allSatisfy { $0.sorted() == lists[0].sorted() }, "\(what): the same list on all three Macs (\(report))")
        let runs = macs.enumerated().map { $0.element.sync(at: pt(60 + Double($0.offset))) }
        expectProbe(runs.allSatisfy(\.uploaded.isEmpty), "\(what): one more run of each uploads nothing (\(runs.map(\.uploaded)))")
    }
}

@Suite(.serialized)
struct SyncThreeMacOverwriteAcceptanceTests {
    private func overwriteScenario(_ key: ThreeMacKey, _ order: OverwriteOrder) throws {
        let r = try ThreeMacRig(key.list, "overwrite", order.testDescription)
        let list = r.list
        try r.upload(r.p.a, edit: 10, sync: 11, r.adding(list.x))
        if order.cTookAsUpload { try r.take(r.c, list.x, at: 12) }
        r.restoreTheViewBeforeEveryUpload()
        try r.upload(r.p.b, edit: order.bDatedLater ? 12.5 : 9.5, sync: 13, r.adding(list.y))
        if order.cSyncsBeforeEditing {
            if order.cTookAsUpload && !order.bDatedLater {
                r.c.sync(at: pt(13.5))
            } else {
                try r.take(r.c, list.y, at: 13.5)
            }
        }
        try r.upload(r.c, edit: 14, sync: 14.5, r.adding(key.third))
        r.settle(first: [order.first], from: 15)
        r.expectSettled(kept: list.start + [list.x, list.y, key.third])
    }

    @Test(arguments: SyncCases.some(ThreeMacKey.fullMatrix, OverwriteOrder.full, 12))
    func nothingIsLostInAnyOrderAfterBOverwritesAsUpload(_ key: ThreeMacKey, _ order: OverwriteOrder) throws {
        try overwriteScenario(key, order)
    }

    @Test(arguments: SyncCases.some(ThreeMacKey.reducedMatrix, OverwriteOrder.reduced))
    func nothingIsLostInOtherListsAfterBOverwritesAsUpload(_ key: ThreeMacKey, _ order: OverwriteOrder) throws {
        try overwriteScenario(key, order)
    }

    @Test(arguments: SyncCases.some(ThreeMacKey.all, DoubleOverwriteOrder.all, 4))
    func nothingIsLostWhenBOverwritesBothAsAndCsUploads(_ key: ThreeMacKey, _ order: DoubleOverwriteOrder) throws {
        let r = try ThreeMacRig(key.list, "double-overwrite", order.testDescription)
        let list = r.list
        try r.upload(r.p.a, edit: 10, sync: 11, r.adding(list.x))
        try r.take(r.c, list.x, at: 12)
        try r.upload(r.c, edit: 12.2, sync: 12.4, r.adding(key.third))
        r.restoreTheViewBeforeEveryUpload()
        try r.upload(r.p.b, edit: 12.5, sync: 13, r.adding(list.y))
        r.settle(first: [], then: order.syncs, from: 15)
        r.expectSettled(kept: list.start + [list.x, list.y, key.third])
    }

    @Test(arguments: SyncCases.some(EditableItem.all, EditedItemOrder.all))
    func asEditOfAnItemIsOnAllThreeAfterBOverwritesIt(_ item: EditableItem, _ order: EditedItemOrder) throws {
        let key = try #require(ThreeMacKey.all.first(where: { $0.list.key == item.list.key }), "setup: a third item for \(item.list.key)")
        let r = try ThreeMacRig(item.list, "edited-item", order.testDescription)
        let list = r.list
        try r.upload(r.p.a, edit: 10, sync: 11) { item.set(&$0, item.name, item.theirs) }
        r.c.sync(at: pt(12))
        try #require(item.read(r.c.config, item.name) == item.theirs, "setup \(r.what): C took A's edit (\(r.report))")
        r.restoreTheViewBeforeEveryUpload()
        try r.upload(r.p.b, edit: order.bDatedLater ? 12.5 : 9.5, sync: 13, r.adding(list.y))
        try r.upload(r.c, edit: 14, sync: 14.5, r.adding(key.third))
        r.settle(first: [order.first], from: 15)
        let versions = r.macs.map { item.read($0.config, item.name) ?? "-" }
        expectProbe(versions.allSatisfy { $0 == item.theirs }, "\(r.what): A's edit of \(item.name) on all three Macs (\(versions))")
        r.expectSettled(kept: list.start.filter { $0 != item.name } + [list.y, key.third])
    }

    @Test(arguments: SyncCases.some(ThreeMacKey.all, 4))
    func anItemBRemovedOnTheOldViewStaysRemovedWhenCAddsOne(_ key: ThreeMacKey) throws {
        let r = try ThreeMacRig(key.list, "b-removes-old-item", "control")
        let list = r.list
        try r.upload(r.p.a, edit: 10, sync: 11, r.adding(list.x))
        try r.take(r.c, list.x, at: 12)
        r.restoreTheViewBeforeEveryUpload()
        try r.upload(r.p.b, edit: 12.5, sync: 13) { list.add(&$0, list.y); list.remove(&$0, list.gone) }
        try r.upload(r.c, edit: 14, sync: 14.5, r.adding(key.third))
        r.settle(first: [.a], from: 15)
        r.expectSettled(kept: list.start.filter { $0 != list.gone } + [list.x, list.y, key.third], removed: [list.gone])
    }

    @Test(arguments: SyncCases.some(ThreeMacKey.all, 4))
    func asUploadThatBSawAndRemovedStaysRemovedWhenCAddsOne(_ key: ThreeMacKey) throws {
        let r = try ThreeMacRig(key.list, "b-removes-upload", "control")
        let list = r.list
        try r.upload(r.p.a, edit: 10, sync: 11, r.adding(list.x))
        try r.take(r.p.b, list.x, at: 12)
        try r.take(r.c, list.x, at: 12.5)
        try r.upload(r.p.b, edit: 13, sync: 13.5) { list.remove(&$0, list.x) }
        try r.upload(r.c, edit: 14, sync: 14.5, r.adding(key.third))
        r.settle(first: [.a], from: 15)
        r.expectSettled(kept: list.start + [key.third], removed: [list.x])
    }

    @Test(arguments: SyncCases.some(ThreeMacKey.all, 4))
    func csOwnRemovalOfAnOldItemStaysRemovedAfterTheOverwrite(_ key: ThreeMacKey) throws {
        let r = try ThreeMacRig(key.list, "c-removes-old-item", "control")
        let list = r.list
        try r.upload(r.p.a, edit: 10, sync: 11, r.adding(list.x))
        try r.take(r.c, list.x, at: 12)
        r.restoreTheViewBeforeEveryUpload()
        try r.upload(r.p.b, edit: 12.5, sync: 13, r.adding(list.y))
        try r.upload(r.c, edit: 14, sync: 14.5) { list.add(&$0, key.third); list.remove(&$0, list.gone) }
        r.settle(first: [.a], from: 15)
        r.expectSettled(kept: list.start.filter { $0 != list.gone } + [list.x, list.y, key.third], removed: [list.gone])
    }

    @Test(arguments: SyncCases.some(ThreeMacKey.all, 4))
    func csOwnRemovalOfAsUploadStaysRemovedAfterTheOverwrite(_ key: ThreeMacKey) throws {
        let r = try ThreeMacRig(key.list, "c-removes-upload", "control")
        let list = r.list
        try r.upload(r.p.a, edit: 10, sync: 11, r.adding(list.x))
        try r.take(r.c, list.x, at: 12)
        r.restoreTheViewBeforeEveryUpload()
        try r.upload(r.p.b, edit: 12.5, sync: 13, r.adding(list.y))
        try r.upload(r.c, edit: 14, sync: 14.5) { list.add(&$0, key.third); list.remove(&$0, list.x) }
        r.settle(first: [.a], from: 15)
        r.expectSettled(kept: list.start + [list.y, key.third], removed: [list.x])
    }
}

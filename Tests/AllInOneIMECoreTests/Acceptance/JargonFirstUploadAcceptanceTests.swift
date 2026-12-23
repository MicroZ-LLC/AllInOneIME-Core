import Foundation
import Testing
@testable import AllInOneIMECore

@Suite
struct JargonFirstUploadAcceptanceTests {
    enum Away: String, CaseIterable, Sendable { case asleep, asleepWithALineNotUploaded, offlineWithALineUploadedOnlyThere }
    enum Meeting: String, CaseIterable, Sendable { case oneAfterTheOther, iCloudKeepsTheFirstUpload, iCloudKeepsTheSecondUpload }

    private func groupThatSyncsWithoutAList(_ names: [String]) throws -> JargonGroup {
        let group = JargonGroup(names)
        for name in names { try group.sync(name) }
        try #require(group.macs.allSatisfy { $0.hasSynced && $0.record == nil } && !group.iCloudHas(.list), "setup: sync is on, no list anywhere")
        return group
    }

    private func expectEveryMac(in group: JargonGroup, toHold text: String, sourceLocation: SourceLocation = #_sourceLocation) throws {
        for mac in group.macs {
            #expect(mac.bytes == Data(text.utf8), "\(mac.name) holds \(mac.text.items)", sourceLocation: sourceLocation)
        }
        try group.expectAgreed(on: JargonText(Data(text.utf8)).items, sourceLocation: sourceLocation)
    }

    @Test func aLineRemovedFromAListMadeAfterTheFirstSyncStaysRemoved() throws {
        let group = try groupThatSyncsWithoutAList(["A", "B"])
        try group.start("one\ntwo\n", first: "A")
        group.remove("two", on: "A")
        try group.sync("A")
        group.add("three", on: "A")
        try group.sync("A")
        for name in ["B", "A", "B"] { try group.sync(name) }
        try expectEveryMac(in: group, toHold: "one\nthree\n")
    }

    @Test func aLineRemovedFromAListMadeWhileSyncWasOffStaysRemoved() throws {
        let group = try groupThatSyncsWithoutAList(["A", "B"])
        group["A"].turn(on: false, byCategory: false, at: group.next())
        try group.sync("A")
        group.save("one\ntwo\n", on: "A")
        group["A"].turn(on: true, byCategory: false, at: group.next())
        for name in ["A", "B", "A", "B"] { try group.sync(name) }
        try #require(group["B"].text.items == ["one", "two"], "setup: B took the list")
        group.remove("two", on: "A")
        try group.sync("A")
        group.add("three", on: "A")
        try group.sync("A")
        for name in ["B", "A", "B"] { try group.sync(name) }
        try expectEveryMac(in: group, toHold: "one\nthree\n")
    }

    @Test func aLineChangedInAListMadeAfterTheFirstSyncReplacesTheOldOne() throws {
        let group = try groupThatSyncsWithoutAList(["A", "B"])
        try group.start("one\ntwo\n", first: "A")
        group.change("two", to: "second", on: "A")
        try group.sync("A")
        group.add("three", on: "A")
        try group.sync("A")
        for name in ["B", "A", "B"] { try group.sync(name) }
        try expectEveryMac(in: group, toHold: "one\nsecond\nthree\n")
    }

    @Test func aRemovedLineAddedAgainStaysWhereItWasAddedAndTheOtherRemovedLineStaysGone() throws {
        let group = try groupThatSyncsWithoutAList(["A", "B"])
        try group.start("one\ntwo\nthree\nfour\n", first: "A")
        for line in ["two", "four"] {
            group.remove(line, on: "A")
            try group.sync("A")
        }
        group.add("two", on: "A")
        try group.sync("A")
        for name in ["B", "A", "B"] { try group.sync(name) }
        try expectEveryMac(in: group, toHold: "one\nthree\ntwo\n")
    }

    @Test(arguments: [["A", "A"], ["A", "B"], ["A", "B", "A"], ["B", "A", "B"]], Away.allCases)
    func aMacThatWasAwayDuringTwoOrMoreUploadsBringsNoRemovedLineBack(_ uploaders: [String], _ away: Away) throws {
        let group = try groupThatSyncsWithoutAList(["A", "B", "C"])
        try group.start("one\ntwo\n", first: "A")
        let isOffline = away == .offlineWithALineUploadedOnlyThere, own = away == .asleep ? [] : ["from C"]
        if isOffline { group.goOffline("C") }
        for line in own { group.add(line, on: "C") }
        if isOffline { try group.sync("C") }
        for (number, name) in uploaders.enumerated() {
            try group.sync(name)
            if number == 0 { group.remove("two", on: name) } else { group.add("line \(number)", on: name) }
            try group.sync(name)
        }
        if isOffline { group.comeBack("C", iCloudKeepsItsFiles: false) }
        try group.sync("C")
        try group.settle()
        try group.expectAgreed(on: ["one"] + (1..<uploaders.count).map { "line \($0)" } + own)
    }

    @Test func aRemovedLineAddedAgainOnAnotherMacStaysWhenTheMacThatWasAwayComesBack() throws {
        let group = try groupThatSyncsWithoutAList(["A", "B", "C"])
        try group.start("one\ntwo\nthree\n", first: "A")
        for line in ["two", "three"] { group.remove(line, on: "A") }
        for name in ["A", "B"] { try group.sync(name) }
        try #require(group["B"].text.items == ["one"], "setup: B saw both lines go")
        group.add("two", on: "B")
        for name in ["B", "C", "A", "B", "C"] { try group.sync(name) }
        try expectEveryMac(in: group, toHold: "one\ntwo\n")
    }

    @Test(arguments: [["A", "B"], ["B", "A"]], Meeting.allCases)
    func listsMadeOnTwoMacsBeforeEitherSawTheOthersAreJoinedWithEachLineOnce(_ order: [String], _ meeting: Meeting) throws {
        let group = try groupThatSyncsWithoutAList(["A", "B"]), areApart = meeting != .oneAfterTheOther
        if areApart { for name in order { group.goOffline(name) } }
        group.save("shared\nmade on A\n", on: "A")
        group.save("made on B\nshared\n", on: "B")
        for name in order { try group.sync(name) }
        if areApart {
            let kept = order[meeting == .iCloudKeepsTheFirstUpload ? 0 : 1]
            for name in [kept] + order.filter({ $0 != kept }) { group.comeBack(name, iCloudKeepsItsFiles: name == kept) }
        }
        try group.settle()
        try group.expectAgreed(on: ["made on A", "made on B", "shared"])
    }
}

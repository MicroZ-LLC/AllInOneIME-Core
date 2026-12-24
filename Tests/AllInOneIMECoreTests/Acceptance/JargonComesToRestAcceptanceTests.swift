import Foundation
import Testing
@testable import AllInOneIMECore

@Suite
struct JargonComesToRestAcceptanceTests {
    enum Edit: String, CaseIterable, Sendable { case removed, changed }
    enum ListMade: String, CaseIterable, Sendable { case beforeTheFirstSync, afterTheFirstSync }

    struct Removal: Sendable, CustomTestStringConvertible {
        let linesAdded: Int, triesNeeded: Int
        var testDescription: String { "\(linesAdded) added one after the other, removed \(triesNeeded) times at most" }
    }

    private func expectRest(of group: JargonGroup, on lines: [String], sourceLocation: SourceLocation = #_sourceLocation) throws {
        let isAtRest = try (1...6).contains { _ in try !group.macs.map { try group.sync($0.name) }.contains(true) }
        let held = group.macs.map { "\($0.name) holds \($0.text.items)" }.joined(separator: ", ")
        #expect(isAtRest, "after 6 rounds the Macs still upload over each other: \(held)", sourceLocation: sourceLocation)
        try group.expectAgreed(on: lines, sourceLocation: sourceLocation)
    }

    @Test(arguments: Edit.allCases)
    func aLineFromTheMacOn078RemovedOrChangedRightAfterTheListsWereJoinedStaysAway(_ edit: Edit) throws {
        let group = JargonGroup(["A", "C"], older: ["C"])
        group.save("old\n", on: "C")
        try group.sync("C")
        group.save("new\n", on: "A")
        try group.sync("A")
        try #require(group["A"].text.items == ["old", "new"], "setup: A joined both lists")
        if edit == .changed { group.change("old", to: "corrected", on: "A") } else { group.remove("old", on: "A") }
        try expectRest(of: group, on: edit == .changed ? ["corrected", "new"] : ["new"])
    }

    @Test func aLineFromTheMacOn078RemovedOnOneUpdatedMacStaysAwayWhileTheOtherAddsALine() throws {
        let group = JargonGroup(["A", "B", "C"], older: ["C"])
        group.save("old\n", on: "C")
        for name in ["C", "A", "B"] { try group.sync(name) }
        group.add("from B", on: "B")
        group.remove("old", on: "A")
        try expectRest(of: group, on: ["from B"])
    }

    @Test(arguments: [true, false])
    func aLineRemovedInOneOfTwoUploadsThatTheMacOn078MissedStaysAway(isTheOtherLineAddedFirst: Bool) throws {
        let group = JargonGroup(["C", "A"], older: ["C"])
        try group.start("old\n", first: "C")
        for isAdding in [isTheOtherLineAddedFirst, !isTheOtherLineAddedFirst] {
            if isAdding { group.add("new", on: "A") } else { group.remove("old", on: "A") }
            try group.sync("A")
        }
        try expectRest(of: group, on: ["new"])
    }

    @Test(arguments: [["C", "A", "B"], ["C", "B", "A"]])
    func aLineRemovedOnEachOfTwoUpdatedMacsStaysAwayWhenTheMacOn078MissedBothUploads(_ order: [String]) throws {
        let group = JargonGroup(order, older: ["C"])
        try group.start("old\nkept\n", first: "C")
        group.add("new", on: "B")
        try group.sync("B")
        group.remove("old", on: "A")
        try group.sync("A")
        group.remove("new", on: "B")
        try expectRest(of: group, on: ["kept"])
    }

    @Test(arguments: ListMade.allCases)
    func aLineRemovedAfterICloudWentBackToAFileWithoutItStaysAway(_ made: ListMade) throws {
        let group = JargonGroup(["A", "B", "C"])
        if made == .afterTheFirstSync {
            for name in ["A", "B", "C"] { try group.sync(name) }
            try group.start("one\n", first: "A")
        } else {
            try group.start("zero\n", first: "A")
            group.save("one\n", on: "A")
            for name in ["A", "B", "C"] { try group.sync(name) }
        }
        group.goOffline("C")
        group.add("two", on: "B")
        for name in ["B", "A"] { try group.sync(name) }
        try #require(group["A"].text.items == ["one", "two"], "setup: A took B's line")
        group.comeBack("C", iCloudKeepsItsFiles: true)
        group.remove("two", on: "A")
        try expectRest(of: group, on: ["one"])
    }

    @Test func aLineOfAnUpdatedMacThatNobodyRemovedReplacesALaterEmptyListOnTheMacOn078() throws {
        let group = JargonGroup(["A", "B", "C"], older: ["C"])
        for name in ["A", "B", "C"] { try group.sync(name) }
        group.save("from B\n", on: "B")
        group.goOffline("B")
        try group.sync("B")
        group.save("", on: "A")
        for name in ["A", "C"] { try group.sync(name) }
        group.comeBack("B", iCloudKeepsItsFiles: true)
        try expectRest(of: group, on: ["from B"])
    }

    @Test func aLineRemovedBeforeICloudKeepsAnEarlierUploadStaysAwayThoughTheMacOn078StillHoldsIt() throws {
        let group = JargonGroup(["A", "B", "C"], older: ["C"])
        for name in ["A", "B", "C"] { try group.sync(name) }
        group.goOffline("B")
        group.add("from B", on: "B")
        try group.sync("B")
        group.add("from A", on: "A")
        for name in ["A", "C"] { try group.sync(name) }
        try #require(group["C"].text.items == ["from A"], "setup: C took A's line")
        group.remove("from A", on: "A")
        group.comeBack("B", iCloudKeepsItsFiles: true)
        try expectRest(of: group, on: ["from B"])
    }

    @Test(arguments: [["A", "C"], ["A", "B", "C"]], [Removal(linesAdded: 1, triesNeeded: 2), Removal(linesAdded: 2, triesNeeded: 1)])
    func aLineOfAnUpdatedMacRemovedOnTheMacOn078StaysRemovedAtTheLatestAtTheSecondTry(_ names: [String], _ removal: Removal) throws {
        let group = JargonGroup(names, older: ["C"]), lines = Array(["two", "three"].prefix(removal.linesAdded))
        try group.start("one\n", first: "C")
        for line in lines {
            group.add(line, on: "A")
            try group.sync("A")
        }
        try group.settle()
        try #require(group["C"].text.items == ["one"] + lines, "setup: C took every line")
        for _ in 1...removal.triesNeeded where group["C"].text.items.contains("two") {
            group.remove("two", on: "C")
            try group.settle()
        }
        try expectRest(of: group, on: ["one"] + lines.filter { $0 != "two" })
    }
}

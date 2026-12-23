import Foundation
import Testing
@testable import AllInOneIMECore

@Suite
struct JargonTooLargeTogetherAcceptanceTests {
    struct Sizes: Sendable, CustomTestStringConvertible {
        let a: Int, b: Int
        var testDescription: String { "\(a) KB and \(b) KB" }
    }

    static let sizes = [Sizes(a: 158, b: 158), Sizes(a: 255, b: 10), Sizes(a: 10, b: 255)]

    static func list(_ name: String, kilobytes: Int) -> String {
        let line = name + String(repeating: "x", count: 1000)
        return (0..<kilobytes).map { "\(line) \(1000 + $0)\n" }.joined()
    }

    private func expectBothRefusedAndIntact(_ group: JargonGroup, _ a: String, _ b: String) {
        for run in 2...4 {
            for name in ["B", "A"] {
                let report = group.report(name)
                #expect(report.uploaded.isEmpty && !report.jargonChanged, "\(name), run \(run): \(report)")
                if name == "B" { #expect(report.refused == [ICloudSync.jargonKey: .outOfRange], "run \(run): \(report.refused)") }
            }
            #expect(group["A"].bytes == Data(a.utf8), "A's list, run \(run)")
            #expect(group["B"].bytes == Data(b.utf8), "B's list, run \(run)")
        }
    }

    private func expectJoined(_ group: JargonGroup, afterShortening name: String) throws {
        let other = name == "A" ? "B" : "A", kept = group[other].text.items
        group.save("short on \(name)\n", on: name)
        try group.settle()
        try group.expectAgreed(on: kept + ["short on \(name)"])
    }

    @Test(arguments: sizes, ["A", "B"])
    func listsOfTwoMacsThatTurnedSyncOnApartStayAsTheyAreUntilOneIsShortEnough(_ sizes: Sizes, _ shortened: String) throws {
        let group = JargonGroup(["A", "B"])
        let a = Self.list("a", kilobytes: sizes.a), b = Self.list("b", kilobytes: sizes.b)
        try #require(max(a.utf8.count, b.utf8.count) <= JargonLibrary.maxFileBytes && (a + b).utf8.count > JargonLibrary.maxFileBytes,
                     "setup: only together too large")
        for name in ["A", "B"] { group.goOffline(name) }
        group.save(a, on: "A")
        group.save(b, on: "B")
        for name in ["A", "B"] { #expect(group.report(name).uploaded.contains(ICloudSync.jargonKey)) }
        group.comeBack("B", iCloudKeepsItsFiles: false)
        group.comeBack("A", iCloudKeepsItsFiles: true)
        expectBothRefusedAndIntact(group, a, b)
        try expectJoined(group, afterShortening: shortened)
    }

    @Test(arguments: ["A", "B"])
    func theyStayAsTheyAreAfterICloudsFilesWereDeletedAndOneMacJoinedAgain(_ shortened: String) throws {
        let group = JargonGroup(["A", "B"])
        let a = Self.list("a", kilobytes: 158), b = Self.list("b", kilobytes: 158)
        try group.start(b, first: "B")
        group.deleteICloudsFiles()
        group["A"].probe.engine.forget()
        group.save(a, on: "A")
        #expect(group.report("A").uploaded.contains(ICloudSync.jargonKey))
        expectBothRefusedAndIntact(group, a, b)
        try expectJoined(group, afterShortening: shortened)
    }
}

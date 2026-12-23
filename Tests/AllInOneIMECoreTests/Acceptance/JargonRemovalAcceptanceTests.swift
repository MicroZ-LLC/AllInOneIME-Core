import Foundation
import Testing
@testable import AllInOneIMECore

@Suite
struct JargonRemovalAcceptanceTests {
    private static func listsInTheCopy(of mac: JargonPlayer) throws -> [Data] {
        let root = try JSONSerialization.jsonObject(with: Data(contentsOf: JargonPair.copyURL(mac.probe))) as? [String: Any]
        let versions = try #require(root?["versions"] as? [[String: Any]], "the copy can be read")
        return versions.compactMap { ($0["text"] as? String).flatMap { Data(base64Encoded: $0) } }
    }

    @Test func aLineCorrectedBeforeTheOtherMacsMergeArrivedStaysCorrected() throws {
        let group = JargonGroup(["A", "B"])
        try group.start("one\ntwo\n", first: "A")
        group.add("typo", on: "B")
        try group.sync("B")
        group.goOffline("B")
        group.add("a", on: "A")
        try group.sync("A")
        try #require(group["A"].text.items.sorted() == ["a", "one", "two", "typo"], "setup: A merged B's line")
        group.change("typo", to: "type", on: "B")
        try group.sync("B")
        group.comeBack("B", iCloudKeepsItsFiles: true)
        try group.settle()
        try group.expectAgreed(on: ["one", "two", "a", "type"])
    }

    @Test func aLineCorrectedWhileTheOtherMacMergesItStaysCorrected() throws {
        let group = JargonGroup(["A", "B"])
        try group.start("one\ntwo\n", first: "A")
        group.add("typo", on: "B")
        try group.sync("B")
        group.add("a", on: "A")
        var corrected = false
        try group.sync("A") {
            group.change("typo", to: "type", on: "B")
            recordIfThrown { try group.sync("B") }
            corrected = true
        }
        try #require(corrected && group["B"].text.items == ["one", "two", "type"], "setup: B uploaded during A's run")
        try group.settle()
        try group.expectAgreed(on: ["one", "two", "a", "type"])
    }

    @Test func aLineRemovedBeforeFortyUploadsTheOtherMacNeverSawStaysRemoved() throws {
        let group = JargonGroup(["A", "B"])
        try group.start("one\ntwo\ndraft 0\n", first: "A")
        group.goOffline("A")
        group.remove("two", on: "A")
        try group.sync("A")
        for number in 1...40 {
            group.change("draft \(number - 1)", to: "draft \(number)", on: "A")
            try group.sync("A")
        }
        group.add("b", on: "B")
        try group.sync("B")
        group.comeBack("A", iCloudKeepsItsFiles: false)
        try group.settle()
        try group.expectAgreed(on: ["one", "draft 40", "b"])
    }

    @Test func thePrivateCopyOfListsNearTheSizeLimitStaysUnderItsOwn() throws {
        let group = JargonGroup(["A", "B"])
        let large = JargonTooLargeTogetherAcceptanceTests.list("large", kilobytes: 240)
        try group.start(large, first: "A")
        for number in 1...6 {
            group.add("a\(number)", on: "A")
            for name in ["A", "B"] {
                try group.sync(name)
                let lists = try Self.listsInTheCopy(of: group[name]), bytes = lists.map(\.count).reduce(0, +)
                #expect(bytes <= 1_048_576 && lists.count == min(number + 1, 4), "\(name): \(lists.count) lists, \(bytes) bytes")
                #expect(lists.first == group[name].bytes, "\(name): the newest list comes first")
            }
        }
        try group.expectAgreed(on: JargonText(Data(large.utf8)).items + (1...6).map { "a\($0)" })
    }
}

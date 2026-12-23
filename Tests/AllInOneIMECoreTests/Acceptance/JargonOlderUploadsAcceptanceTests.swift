import Foundation
import Testing
@testable import AllInOneIMECore

@Suite
struct JargonOlderUploadsAcceptanceTests {
    enum Deletion: String, CaseIterable, Sendable { case never, beforeTheFirstLine, beforeTheOlderMacsLine, beforeTheOfflineMacsUpload, beforeTheLastRun }

    struct Order: Sendable, CustomTestStringConvertible {
        let first: String, hasALineNotUploaded: Bool
        var testDescription: String { "\(first) first\(hasALineNotUploaded ? ", a line on B not uploaded yet" : "")" }
    }

    static let orders = ["A", "B", "C"].flatMap { first in [false, true].map { Order(first: first, hasALineNotUploaded: $0) } }

    @Test(arguments: orders, Deletion.allCases)
    func aLineAMacOn078ReadAndThenReplacedStaysOnTheUpdatedMacs(_ order: Order, _ deletion: Deletion) throws {
        let group = JargonGroup(["A", "B", "C"], older: ["C"])
        func delete(_ moment: Deletion) { if deletion == moment { group.deleteICloudsFiles() } }
        try group.start("one\ntwo\n", first: order.first)
        group.goOffline("A")

        delete(.beforeTheFirstLine)
        group.add("b1", on: "B")
        try group.sync("B")
        try group.sync("C")
        try #require(group["C"].text.items == ["one", "two", "b1"], "setup: 0.7.8 took B's line")
        delete(.beforeTheOlderMacsLine)
        group.add("c2", on: "C")
        try group.sync("C")
        try group.sync("B")
        try #require(group["B"].text.items.sorted() == ["b1", "c2", "one", "two"], "setup: B took 0.7.8's line")

        group.add("a3", on: "A")
        delete(.beforeTheOfflineMacsUpload)
        if deletion == .beforeTheOfflineMacsUpload {
            group.comeBack("A", iCloudKeepsItsFiles: false)
            try group.sync("A")
        } else {
            try group.sync("A")
            group.comeBack("A", iCloudKeepsItsFiles: true)
        }
        try group.sync("C")
        group.add("c4", on: "C")
        try group.sync("C")

        delete(.beforeTheLastRun)
        if order.hasALineNotUploaded { group.add("b5", on: "B") }
        try group.sync("B")
        try group.settle()
        try group.expectAgreed(on: ["one", "two", "b1", "a3"] + (order.hasALineNotUploaded ? ["b5"] : []), butMayHold: ["c2", "c4"])
        if deletion == .never { #expect(group["B"].text.items.contains("c4"), "0.7.8's last upload is taken: \(group["B"].text.items)") }
    }
}

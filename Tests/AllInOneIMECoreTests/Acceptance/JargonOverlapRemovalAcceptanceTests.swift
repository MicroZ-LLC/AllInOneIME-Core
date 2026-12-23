import Foundation
import Testing
@testable import AllInOneIMECore

@Suite
struct JargonOverlapRemovalAcceptanceTests {
    @Test func aLineRemovedAfterTwoRunsOverlappedStaysRemoved() throws {
        let pair = try JargonPair("one\ntwo\n")
        pair.bothSave("one\ntwo\na\n", "one\ntwo\nb\n")
        pair.sync(pair.a)
        JargonMergeRulesAcceptanceTests.sync(pair.b, in: pair) {
            pair.save("one\ntwo\na\nc\n", on: pair.a)
            pair.sync(pair.a)
        }
        try #require(try pair.b.jargonItems == ["a", "b", "one", "two"] && pair.cloudText() == "one\ntwo\na\nc\n",
                     "setup: B merged A's line, and its upload gave way to A's (\(pair.a.jargonText.debugDescription))")
        pair.save("one\ntwo\nc\n", on: pair.a)
        pair.sync(pair.a); pair.sync(pair.b); pair.sync(pair.a)
        #expect(pair.b.jargonItems == ["b", "c", "one", "two"], "A removed its line, B never touched it: \(pair.b.jargonText.debugDescription)")
        #expect(pair.a.jargonBytes == pair.b.jargonBytes)
    }

    @Test func aLineRemovedOnTheListAMacMergedStaysRemoved() throws {
        let pair = try JargonPair("one\ntwo\n")
        pair.save("one\ntwo\nb\n", on: pair.b)
        pair.sync(pair.b)
        let bSees = pair.world.path("b-sees")
        probeCopyDrive(pair.drive, bSees)
        pair.save("one\ntwo\na\n", on: pair.a)
        pair.sync(pair.a)
        try #require(pair.a.jargonText == "one\ntwo\na\nb\n", "setup: A merged B's line")
        pair.b.use(drive: bSees)
        pair.save("one\ntwo\n", on: pair.b)
        pair.sync(pair.b)
        probeCopyDrive(bSees, pair.drive)
        pair.b.use(drive: pair.drive)
        pair.sync(pair.a); pair.sync(pair.b); pair.sync(pair.a)
        #expect(pair.a.jargonItems == ["a", "one", "two"], "B removed its line, A never touched it: \(pair.a.jargonText.debugDescription)")
        #expect(pair.a.jargonBytes == pair.b.jargonBytes)
    }
}

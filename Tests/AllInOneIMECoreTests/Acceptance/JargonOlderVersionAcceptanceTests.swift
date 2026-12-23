import AllInOneIMETestSupport
import Foundation
import Testing
@testable import AllInOneIMECore

@Suite
struct JargonOlderVersionAcceptanceTests {
    final class Group {
        let pair: JargonPair
        let old: OlderJargonMac078
        let clock: Double

        init(_ start: String, clock: Double = 0, joiningWith own: String? = nil) throws {
            pair = try JargonPair(start)
            self.clock = clock
            let file = pair.world.root.appendingPathComponent("macs/old/jargon.txt")
            try FileManager.default.createDirectory(at: file.deletingLastPathComponent(), withIntermediateDirectories: true)
            old = OlderJargonMac078(id: "mac-on-0.7.8", file: file, folder: pair.a.engine.folder)
            if let own { try saveOld(own) }
            try syncOld()
            try #require(own != nil || text == start, "setup: 0.7.8 took the list")
        }

        var text: String { (try? String(contentsOf: old.file, encoding: .utf8)) ?? "<none>" }

        func saveOld(_ text: String) throws {
            try Data(text.utf8).write(to: old.file)
            probeTouch(old.file, pair.tick().addingTimeInterval(clock * 60))
        }

        @discardableResult
        func syncOld() throws -> OlderJargonMac078.Outcome { try old.run(at: pair.tick().addingTimeInterval(clock * 60)) }

        func settle() throws {
            for _ in 0..<3 {
                for mac in [pair.a, pair.b] { pair.sync(mac) }
                try syncOld()
            }
        }

        func expectAll(_ lines: [String]) throws {
            #expect(pair.a.jargonItems == lines.sorted(), "\(pair.a.jargonText.debugDescription)")
            pair.expectBoth(pair.a.jargonText)
            #expect(text == pair.a.jargonText, "0.7.8: \(text.debugDescription)")
            #expect(try syncOld() == .init(), "0.7.8 is quiet")
        }
    }

    @Test(arguments: [0.0, 90], [false, true])
    func anUploadByAMacOn078ThatHadNotReadOursTakesNoLineAway(_ clock: Double, _ readsBetween: Bool) throws {
        let group = try Group("one\ntwo\n", clock: clock), pair = group.pair
        pair.save("one\ntwo\na\n", on: pair.a)
        pair.sync(pair.a); pair.sync(pair.b)
        try group.saveOld("one\ntwo\nfrom 0.7.8\n")
        #expect(try group.syncOld().uploaded)
        try #require(try pair.cloudText() == "one\ntwo\nfrom 0.7.8\n", "setup: 0.7.8 replaced the whole file")
        if readsBetween { pair.save("one\ntwo\na\nb\n", on: pair.b) }
        try group.settle()
        try group.expectAll(["one", "two", "a", "from 0.7.8"] + (readsBetween ? ["b"] : []))
    }

    @Test func aLineAMacOn078RemovedFromTheListItReadIsGone() throws {
        let group = try Group("one\ntwo\nthree\n"), pair = group.pair
        pair.save("one\ntwo\nthree\na\n", on: pair.a)
        try group.settle()
        try #require(group.text == "one\ntwo\nthree\na\n", "setup: 0.7.8 read A's line")
        try group.saveOld("one\nthree\n")
        pair.save("one\ntwo\nthree\na\nb\n", on: pair.b)
        try group.syncOld()
        try group.settle()
        try group.expectAll(["one", "three", "b"])
    }

    @Test func aLineItHeldGoesAndOnesItNeverSawStayInOneUpload() throws {
        let group = try Group("one\ntwo\n"), pair = group.pair
        pair.save("one\ntwo\nunseen\n", on: pair.a)
        pair.sync(pair.a); pair.sync(pair.b)
        try group.saveOld("one\nfrom 0.7.8\n")
        try group.syncOld()
        try group.settle()
        try group.expectAll(["one", "unseen", "from 0.7.8"])
    }

    @Test func manyUploadsBy078InARowTakeNothing() throws {
        let group = try Group("one\n"), pair = group.pair
        for number in 1...12 {
            pair.save(pair.a.jargonText + "a\(number)\n", on: pair.a)
            pair.sync(pair.a)
            try group.saveOld(group.text + "old\(number)\n")
            try group.syncOld()
            pair.sync(pair.a); pair.sync(pair.b)
            if number.isMultiple(of: 3) { try group.syncOld() }
        }
        try group.settle()
        let lines = Set(pair.a.jargonItems)
        #expect(lines.isSuperset(of: ["one"] + (1...12).map { "a\($0)" }), "\(lines.sorted())")
        try group.expectAll(lines.sorted())
    }

    @Test func aMacOn078TurnedOffAndOnLosesNoLineOfOurs() throws {
        let group = try Group("one\ntwo\n"), pair = group.pair
        group.old.isOn = false
        try group.syncOld()
        pair.save("one\ntwo\na\n", on: pair.a)
        pair.sync(pair.a); pair.sync(pair.b)
        try group.saveOld("one\ntwo\nfrom 0.7.8\n")
        group.old.isOn = true
        try group.syncOld()
        try group.settle()
        try group.expectAll(["one", "two", "a", "from 0.7.8"])
    }

    @Test func aLineRemovedAfterAMacOn078JoinedStaysRemoved() throws {
        let group = try Group("one\ntwo\n", joiningWith: "one\nfrom 0.7.8\n"), pair = group.pair
        for mac in [pair.a, pair.b] { pair.sync(mac) }
        try #require(pair.a.jargonItems == ["from 0.7.8", "one", "two"], "setup: the join's merge is on A")
        pair.save("one\nfrom 0.7.8\n", on: pair.a)
        pair.sync(pair.a)
        try group.syncOld()
        #expect(group.text == "one\nfrom 0.7.8\n", "0.7.8 merged the removed line back: \(group.text.debugDescription)")
        try group.settle()
        try group.expectAll(["one", "from 0.7.8"])
    }

    @Test func aLineAddedHereAndOn078InAnotherPlaceMovesNothingBackAndForth() throws {
        let group = try Group("one\ntwo\n"), pair = group.pair
        pair.save("one\ntwo\nsame\n", on: pair.a)
        pair.sync(pair.a); pair.sync(pair.b)
        try group.saveOld("same\r\none\r\ntwo\r\n")
        try group.syncOld()
        for mac in [pair.a, pair.b] { #expect(pair.sync(mac).uploaded.isEmpty, "the lines are the same: iCloud's file is taken as it is") }
        pair.expectBoth("same\r\none\r\ntwo\r\n")
    }

    @Test func anOlderTextInTheCopyThatWasDamagedTakesNoLineAway() throws {
        let group = try Group("one\ntwo\n"), pair = group.pair
        pair.save("one\ntwo\na\n", on: pair.a)
        pair.sync(pair.a); pair.sync(pair.b)
        for mac in [pair.a, pair.b] {
            let url = JargonPair.copyURL(mac)
            let good = Data("one\ntwo\n".utf8).base64EncodedString(), damaged = Data("one\ntwo\na\n".utf8).base64EncodedString()
            let copy = try String(contentsOf: url, encoding: .utf8)
            try #require(copy.contains(good), "setup: the copy holds the list before A's line")
            try Data(copy.replacingOccurrences(of: good, with: damaged).utf8).write(to: url)
        }
        try group.saveOld("one\ntwo\nfrom 0.7.8\n")
        try group.syncOld()
        try group.settle()
        try group.expectAll(["one", "two", "a", "from 0.7.8"])
    }

    @Test func version078ReadsTheEntryWeWrite() throws {
        let group = try Group("one\n"), pair = group.pair
        for (number, mac) in [pair.a, pair.b, pair.a].enumerated() {
            pair.save(mac.jargonText + "line \(number)\n", on: mac)
            pair.sync(mac); pair.sync(mac === pair.a ? pair.b : pair.a)
        }
        let file = try JSONSerialization.jsonObject(with: Data(contentsOf: pair.cloudURL(.settings))) as? [String: Any]
        let entry = try #require(file?[ICloudSync.jargonKey] as? [String: Any])
        let modified = try #require(entry["modified"] as? String)
        #expect(ICloudSync.date(modified) != nil && (entry["by"] as? String)?.isEmpty == false && entry["deleted"] == nil)
        #expect((entry["value"] as? [String: String])?["sha256"]?.count == 64 && (entry["value"] as? [String: String])?.count == 1)
        try group.syncOld()
        #expect(group.text == pair.a.jargonText)
    }
}

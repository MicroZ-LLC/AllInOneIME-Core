import AllInOneIMETestSupport
import Foundation
import Testing
@testable import AllInOneIMECore

@Suite
struct JargonMergeSafetyAcceptanceTests {
    static let start = "one\ntwo\n"
    static let limit = JargonLibrary.maxFileBytes

    private func meeting(_ onA: String = start + "a\n", _ onB: String = start + "b\n", from start: String = start) throws -> JargonPair {
        let pair = try JargonPair(start)
        pair.bothSave(onA, onB)
        pair.sync(pair.a)
        return pair
    }

    @Test(.enabled(if: Quality079Permissions.hold, "this process reads a 000 file (root): the case can't be made"))
    func aFileThatCouldNotBeReadIsMergedOnceItCan() throws {
        let pair = try meeting()
        let fm = FileManager.default, path = pair.b.jargonURL.path
        try fm.setAttributes([.posixPermissions: 0o000], ofItemAtPath: path)
        pair.sync(pair.b)
        try fm.setAttributes([.posixPermissions: 0o600], ofItemAtPath: path)
        pair.sync(pair.b); pair.sync(pair.a)
        pair.expectBoth("one\ntwo\nb\na\n")
    }

    @Test func aListThatComesDownLateIsMergedWhenItIsHere() throws {
        let pair = try JargonPair("one\ntwo\nthree\n")
        let before = try Data(contentsOf: pair.cloudURL(.list))
        pair.bothSave("one\nthree\na\n", "one\ntwo\nb\n")
        pair.sync(pair.a)
        let arrived = try Data(contentsOf: pair.cloudURL(.list))
        try before.write(to: pair.cloudURL(.list))
        for _ in 0..<3 { #expect(pair.sync(pair.b).waitingFor.contains(.jargon) && pair.b.jargonText == "one\ntwo\nb\n") }
        try arrived.write(to: pair.cloudURL(.list))
        pair.sync(pair.b); pair.sync(pair.a)
        pair.expectBoth("one\nb\na\n")
    }

    @Test func aSaveDuringTheMergeIsMergedToo() throws {
        let pair = try meeting("two\na\n")
        var e = pair.b.engine
        let now = pair.tick()
        e.now = { now }
        e.beforeJargonCheck = { if $0 < 4 { pair.b.save("two\nb\nsave \($0)\n", at: now) } }
        let report = e.run()
        #expect(report.uploaded.contains(ICloudSync.jargonKey) && report.jargonChanged, "\(report)")
        pair.sync(pair.a)
        pair.expectBoth("two\nb\nsave 3\na\n")
    }

    @Test func aFileThatKeepsChangingIsLeftAloneAndMergedByTheNextRun() throws {
        let pair = try meeting()
        let entry = try pair.cloudEntry()
        var e = pair.b.engine
        let now = pair.tick()
        e.now = { now }
        e.beforeJargonCheck = { pair.b.save(Self.start + "b\nsave \($0)\n", at: now) }
        let report = e.run()
        #expect(report.waitingFor.contains(.jargon) && report.uploaded.isEmpty && !report.jargonChanged, "\(report)")
        #expect(try pair.cloudEntry() == entry && pair.cloudText() == Self.start + "a\n")
        let saved = pair.b.jargonText
        #expect(saved.hasPrefix(Self.start + "b\nsave "))
        pair.sync(pair.b); pair.sync(pair.a)
        pair.expectBoth(saved + "a\n")
    }

    @Test func theTargetOfALinkIsWrittenAndTheLinkStays() throws {
        let pair = try meeting()
        let target = pair.world.root.appendingPathComponent("dotfiles/terms.txt"), link = pair.b.jargonURL
        try FileManager.default.createDirectory(at: target.deletingLastPathComponent(), withIntermediateDirectories: true)
        try FileManager.default.moveItem(at: link, to: target)
        try FileManager.default.createSymbolicLink(at: link, withDestinationURL: target)
        pair.sync(pair.b); pair.sync(pair.a)
        pair.expectBoth("one\ntwo\nb\na\n")
        #expect(try String(contentsOf: target, encoding: .utf8) == "one\ntwo\nb\na\n")
        #expect(try FileManager.default.destinationOfSymbolicLink(atPath: link.path) == target.path)
    }

    @Test(arguments: [false, true])
    func bothChangedWhileOneMacsSwitchWasOff(_ allOfSync: Bool) throws {
        let pair = try JargonPair("one\ntwo\nthree\n")
        func turn(_ on: Bool) {
            pair.b.edit(at: pair.tick()) { if allOfSync { $0.iCloudSync.enabled = on } else { $0.iCloudSync.jargon = on } }
            pair.sync(pair.b)
        }
        turn(false)
        pair.bothSave("one\ntwo\nthree\na\n", "one\ntwo\nb\n")
        pair.sync(pair.a)
        #expect(pair.sync(pair.b).uploaded.isEmpty && pair.b.jargonText == "one\ntwo\nb\n")
        #expect(try pair.cloudText() == "one\ntwo\nthree\na\n")
        turn(true)
        pair.sync(pair.a)
        #expect(pair.b.jargonItems.filter { $0 != "three" } == ["a", "b", "one", "two"], "\(pair.b.jargonText.debugDescription)")
        pair.expectBoth(pair.b.jargonText)
    }

    @Test(arguments: [-1, 0, 1])
    func aMergeIsTakenUpToTheLimitAndLeftOutAboveIt(_ over: Int) throws {
        let half = Self.limit / 2
        let onA = Self.start + String(repeating: "a", count: half) + "\n"
        let onB = Self.start + String(repeating: "b", count: Self.limit + over - onA.utf8.count - 1) + "\n"
        let merged = onB + onA.dropFirst(Self.start.count)
        try #require(merged.utf8.count == Self.limit + over, "setup: the merge's size")
        let pair = try meeting(onA, onB)
        let entry = try pair.cloudEntry(), report = pair.sync(pair.b)
        guard over > 0 else {
            pair.sync(pair.a)
            return pair.expectBoth(merged)
        }
        #expect(report.refused == [ICloudSync.jargonKey: .outOfRange] && report.rejected == report.refused, "said once as new: \(report)")
        for _ in 0..<2 {
            pair.sync(pair.a)
            let again = pair.sync(pair.b)
            #expect(again.refused == [ICloudSync.jargonKey: .outOfRange] && again.rejected.isEmpty && again.uploaded.isEmpty, "\(again)")
        }
        #expect(pair.a.jargonText == onA && pair.b.jargonText == onB)
        #expect(try pair.cloudEntry() == entry && pair.cloudText() == onA)
        pair.save(Self.start + "a\n", on: pair.a)
        pair.sync(pair.a)
        #expect(pair.sync(pair.b).refused.isEmpty)
        pair.sync(pair.a)
        pair.expectBoth(onB + "a\n")
    }

    @Test(arguments: [2, 7, 8, 9, 20])
    func aMacThatSleptThroughManyUploadsKeepsItsLineAndItsRemoval(_ uploads: Int) throws {
        let pair = try JargonPair("one\ntwo\nthree\n")
        for number in 1...uploads {
            pair.save(pair.a.jargonText + "a\(number)\n", on: pair.a)
            pair.sync(pair.a)
        }
        pair.save("one\nb\nthree\n", on: pair.b)
        pair.sync(pair.b); pair.sync(pair.a)
        pair.expectBoth("one\nb\nthree\n" + (1...uploads).map { "a\($0)\n" }.joined())
    }

    @Test(arguments: [3, 12])
    func anUploadMadeFromAnOldListTakesNoLineFromAMacWithManyNewerOnes(_ uploads: Int) throws {
        let pair = try JargonPair("one\ntwo\n")
        let apart = pair.world.path("apart")
        probeCopyDrive(pair.drive, apart)
        for number in 1...uploads {
            pair.save(pair.a.jargonText + "a\(number)\n", on: pair.a)
            pair.sync(pair.a)
        }
        pair.b.use(drive: apart)
        pair.save("one\ntwo\nb\n", on: pair.b)
        pair.sync(pair.b)
        probeCopyDrive(apart, pair.drive)
        pair.b.use(drive: pair.drive)
        pair.sync(pair.a); pair.sync(pair.b)
        #expect(pair.a.jargonItems == (["b", "one", "two"] + (1...uploads).map { "a\($0)" }).sorted(), "\(pair.a.jargonText.debugDescription)")
        pair.expectBoth(pair.a.jargonText)
    }

    struct Texts: Sendable, CustomTestStringConvertible {
        let what: String, start: String, first: String, second: String, result: String
        var testDescription: String { what }
    }

    static let texts = [
        Texts(what: "both began empty", start: "", first: "a\n", second: "b\n", result: "b\na\n"),
        Texts(what: "only blank lines here", start: "\n\n", first: "\n\na\n", second: "\n\n\n", result: "\n\n\na\n"),
        Texts(what: "only blank lines there", start: "one\n", first: "\n \n", second: "one\nb\n", result: "b\n"),
        Texts(what: "a byte order mark there", start: "one\n", first: "\u{FEFF}a\none\n", second: "one\nb\n", result: "one\nb\na\n"),
        Texts(what: "a byte order mark here", start: "\u{FEFF}one\n", first: "one\na\n", second: "\u{FEFF}one\nb\n", result: "one\nb\na\n"),
        Texts(what: "the same line with spaces at its end", start: "one\n", first: "one\nnew  \n", second: "one\nnew\nb\n", result: "one\nnew\nb\n"),
        Texts(what: "spaces put at a line's end there", start: "one\ntwo\n", first: "one  \ntwo\n", second: "one\ntwo\nb\n", result: "one  \ntwo\nb\n"),
        Texts(what: "Windows line ends here", start: "one\r\n", first: "one\r\na\r\n", second: "one\r\nb\r\n", result: "one\r\nb\r\na\r\n"),
        Texts(what: "Windows line ends here, none at the end", start: "one\r\n", first: "one\r\na\r\n", second: "one\r\nb",
              result: "one\r\nb\r\na\r\n"),
        Texts(what: "no last line end on either", start: "one", first: "one\na", second: "one\nb", result: "one\nb\na"),
        Texts(what: "no last line end here", start: "one\n", first: "one\na\n", second: "one\nb", result: "one\nb\na\n"),
        Texts(what: "line ends changed there", start: "one\ntwo\n", first: "one\r\ntwo\r\n", second: "one\ntwo\nb\n", result: "one\r\ntwo\r\nb\n"),
        Texts(what: "Chinese, Japanese and emoji", start: "抓手：着力点\nかな\n👩‍👩‍👧\n", first: "抓手：着力点\nかな\n👩‍👩‍👧\n赋能 = 帮助\n🇯🇵\n",
              second: "抓手：发力点\nカナ\n👩‍👩‍👧\n", result: "抓手：发力点\nカナ\n👩‍👩‍👧\n赋能 = 帮助\n🇯🇵\n"),
        Texts(what: "one letter written in two ways", start: "one\n", first: "one\ncaf\u{E9}\n", second: "one\ncafe\u{301}\n",
              result: "one\ncafe\u{301}\ncaf\u{E9}\n"),
        Texts(what: "upper and lower case", start: "one\n", first: "one\napi\n", second: "one\nAPI\n", result: "one\nAPI\napi\n")
    ]

    @Test(arguments: texts)
    func unusualTextIsMergedLineByLine(_ texts: Texts) throws {
        let pair = try JargonPair(texts.start)
        pair.bothSave(texts.first, texts.second)
        pair.sync(pair.a); pair.sync(pair.b); pair.sync(pair.a)
        pair.expectBoth(texts.result, texts.what)
    }

    @Test func aFileMissingHereWhenTheUploadWasMadeFromAnOlderListTakesICloudsList() throws {
        let pair = try JargonPair("one\ntwo\n")
        let apart = pair.world.path("apart")
        probeCopyDrive(pair.drive, apart)
        pair.b.use(drive: apart)
        pair.save("one\ntwo\nb\n", on: pair.b)
        pair.sync(pair.b)
        pair.save("one\ntwo\na\n", on: pair.a)
        pair.sync(pair.a)
        probeCopyDrive(apart, pair.drive)
        pair.b.use(drive: pair.drive)
        try FileManager.default.removeItem(at: pair.a.jargonURL)
        pair.sync(pair.a); pair.sync(pair.b); pair.sync(pair.a); pair.sync(pair.b)
        #expect(pair.b.jargonItems.filter { $0 != "a" } == ["b", "one", "two"], "\(pair.b.jargonText.debugDescription)")
    }
}

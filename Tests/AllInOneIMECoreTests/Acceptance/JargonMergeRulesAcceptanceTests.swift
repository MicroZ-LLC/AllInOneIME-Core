import AllInOneIMETestSupport
import Foundation
import Testing
@testable import AllInOneIMECore

@Suite
struct JargonMergeRulesAcceptanceTests {
    static let start = "one\ntwo\nthree\n"

    struct Meeting: Sendable, CustomTestStringConvertible {
        let what: String, first: String, second: String, result: String
        var testDescription: String { what }
    }

    static let meetings = [
        Meeting(what: "lines put in between stay in between, the other Mac's come last", first: "a1\none\na2\ntwo\nthree\n",
                second: "one\nb1\ntwo\nthree\nb2\n", result: "one\nb1\ntwo\nthree\nb2\na1\na2\n"),
        Meeting(what: "each removed another line", first: "two\nthree\n", second: "one\ntwo\n", result: "two\n"),
        Meeting(what: "one removed, the other added", first: "one\nthree\n", second: "one\ntwo\nthree\nnew\n", result: "one\nthree\nnew\n"),
        Meeting(what: "one added, the other removed", first: "one\ntwo\nthree\nnew\n", second: "one\nthree\n", result: "one\nthree\nnew\n"),
        Meeting(what: "both changed one line", first: "one\ntwo = A\nthree\n", second: "one\ntwo = B\nthree\n",
                result: "one\ntwo = B\nthree\ntwo = A\n"),
        Meeting(what: "one removed the line the other changed", first: "one\nthree\n", second: "one\ntwo = B\nthree\n",
                result: "one\ntwo = B\nthree\n"),
        Meeting(what: "one changed the line the other removed", first: "one\ntwo = A\nthree\n", second: "one\nthree\n",
                result: "one\nthree\ntwo = A\n"),
        Meeting(what: "both removed one line and added one", first: "one\nthree\na\n", second: "one\nthree\nb\n", result: "one\nthree\nb\na\n"),
        Meeting(what: "both added the same line among others", first: "same\none\ntwo\nthree\na\n", second: "one\ntwo\nthree\nb\nsame\n",
                result: "one\ntwo\nthree\nb\nsame\na\n"),
        Meeting(what: "the second put the lines in another order", first: "one\ntwo\nthree\na\n", second: "three\none\ntwo\n",
                result: "three\none\ntwo\na\n"),
        Meeting(what: "one emptied its list, the other added", first: "", second: "one\ntwo\nthree\nb\n", result: "b\n"),
        Meeting(what: "the other emptied its list", first: "one\ntwo\nthree\na\n", second: "", result: "a\n")
    ]

    @Test(arguments: meetings, [false, true])
    func whatBothMacsChangedIsOnBothMacs(_ meeting: Meeting, _ firstMacSavedLast: Bool) throws {
        let pair = try JargonPair(Self.start)
        if firstMacSavedLast {
            pair.save(meeting.second, on: pair.b)
            pair.save(meeting.first, on: pair.a)
        } else {
            pair.bothSave(meeting.first, meeting.second)
        }
        pair.sync(pair.a)
        let merge = pair.sync(pair.b)
        #expect(merge.uploaded.contains(ICloudSync.jargonKey) || (try? pair.cloudText()) == meeting.first, "\(merge)")
        pair.sync(pair.a)
        pair.expectBoth(meeting.result, meeting.what)
    }

    @Test func theSameChangeOnBothMacsStaysOnceAndIsUploadedOnce() throws {
        let pair = try JargonPair(Self.start)
        pair.bothSave("one\nthree\nnew\n", "one\nthree\nnew\n")
        #expect(pair.sync(pair.a).uploaded == [ICloudSync.jargonKey])
        let entry = try pair.cloudEntry()
        #expect(pair.sync(pair.b).uploaded.isEmpty)
        pair.expectBoth("one\nthree\nnew\n")
        #expect(try pair.cloudEntry() == entry)
    }

    @Test func nothingIsUploadedWhenICloudAlreadyHoldsTheResult() throws {
        let pair = try JargonPair(Self.start)
        pair.bothSave("one\ntwo\nthree\nshared\nonly A\n", "one\ntwo\nthree\nshared\n")
        pair.sync(pair.a)
        let entry = try pair.cloudEntry(), report = pair.sync(pair.b)
        #expect(report.uploaded.isEmpty && report.jargonChanged, "\(report)")
        #expect(try pair.cloudEntry() == entry)
        pair.expectBoth("one\ntwo\nthree\nshared\nonly A\n")
    }

    @Test(arguments: [-90.0, -3, 0, 45])
    func theMergeIsStampedAfterTheUploadItReplacesWhateverTheClockSays(_ minutesWrong: Double) throws {
        let pair = try JargonPair(Self.start)
        pair.save(Self.start + "a\n", on: pair.a)
        pair.sync(pair.a)
        let theirs = try pair.cloudEntry()
        let wrong = pair.tick().addingTimeInterval(minutesWrong * 60)
        pair.b.jargon(Self.start + "b\n", at: wrong)
        pair.b.sync(at: wrong)
        let mine = try pair.cloudEntry()
        #expect(mine.stamp > theirs.stamp && mine.stamp.by == pair.b.state.macID, "\(mine.stamp) after \(theirs.stamp)")
        pair.sync(pair.a)
        #expect(pair.a.jargonText == Self.start + "b\na\n" && pair.b.jargonText == pair.a.jargonText)
    }

    @Test func whatThreeMacsChangedAtOnceIsOnAllThree() throws {
        let pair = try JargonPair(Self.start)
        let c = ProbeMac("pair-C", in: pair.world, drive: pair.drive) { $0.iCloudSync.recentQuestions = true }
        for mac in [c, pair.a, pair.b] { pair.sync(mac) }
        pair.bothSave("one\ntwo\na\n", "one\nb\nthree\n")
        pair.save("c\none\ntwo\nthree\n", on: c)
        for mac in [pair.a, pair.b, c, pair.a, pair.b] { pair.sync(mac) }
        pair.expectEach([pair.a, pair.b, c], "c\none\nb\na\n")
    }

    @Test func aLineRemovedAndAddedAgainStays() throws {
        let pair = try JargonPair(Self.start)
        pair.save("one\nthree\n", on: pair.a)
        pair.sync(pair.a); pair.sync(pair.b)
        pair.bothSave("one\nthree\ntwo\n", "one\nthree\nb\n")
        pair.sync(pair.b); pair.sync(pair.a); pair.sync(pair.b)
        pair.expectBoth("one\nthree\ntwo\nb\n")
    }

    @Test func afterTheUpdateNoLineIsLostAndARemovedLineComesBackAtMostOnce() throws {
        let pair = try JargonPair(Self.start)
        for mac in [pair.a, pair.b] { try Self.asOfTheVersionBefore(mac, pair) }
        pair.bothSave("one\nthree\na\n", "one\ntwo\nthree\nb\n")
        pair.sync(pair.a); pair.sync(pair.b); pair.sync(pair.a)
        #expect(pair.b.jargonItems.filter { $0 != "two" } == ["a", "b", "one", "three"] && pair.b.jargonItems.count <= 5, "\(pair.b.jargonText.debugDescription)")
        let joined = pair.b.jargonText
        pair.expectBoth(joined)
        pair.bothSave(joined.replacingOccurrences(of: "two\n", with: ""), joined + "later\n")
        pair.sync(pair.a); pair.sync(pair.b); pair.sync(pair.a)
        #expect(pair.a.jargonItems == ["a", "b", "later", "one", "three"] && pair.a.jargonBytes == pair.b.jargonBytes,
                "\(pair.a.jargonText.debugDescription)")
    }

    private static func asOfTheVersionBefore(_ mac: ProbeMac, _ pair: JargonPair) throws {
        pair.removeCopy(of: mac)
        var state = mac.state
        state.entries[ICloudSync.jargonKey]?.olderUploads = nil
        try state.write(to: mac.engine.stateURL)
        var entry = try pair.cloudEntry()
        entry.olderUploads = nil
        let url = pair.cloudURL(.settings)
        try ICloudSync.RemoteSettings.parse(Data(contentsOf: url)).patched(with: [ICloudSync.jargonKey: entry]).write(to: url)
    }

    enum BadCopy: String, CaseIterable, Sendable { case ofAnEarlierList, withAnotherText, withAnotherTextAndItsHash, cutShort, empty }

    @Test(arguments: BadCopy.allCases)
    func aCopyThatIsNotTheAgreedListIsNotUsed(_ bad: BadCopy) throws {
        let pair = try JargonPair(Self.start)
        let url = JargonPair.copyURL(pair.b), earlier = try Data(contentsOf: url)
        pair.save("one\nthree\n", on: pair.a)
        pair.sync(pair.a); pair.sync(pair.b)
        try Self.copy(bad, earlier: earlier, now: Data(contentsOf: url)).write(to: url)
        pair.bothSave("one\nthree\na\n", "one\ntwo\nthree\n")
        pair.sync(pair.a); pair.sync(pair.b); pair.sync(pair.a)
        #expect(pair.b.jargonItems == ["a", "one", "three", "two"], "the line added again on B is there: \(pair.b.jargonText.debugDescription)")
        pair.expectBoth(pair.b.jargonText)
    }

    private static func copy(_ bad: BadCopy, earlier: Data, now: Data) throws -> Data {
        switch bad {
        case .ofAnEarlierList: return earlier
        case .cutShort: return now.dropLast(now.count / 2)
        case .empty: return Data()
        case .withAnotherText, .withAnotherTextAndItsHash:
            var root = try #require(JSONSerialization.jsonObject(with: now) as? [String: Any])
            var versions = try #require(root["versions"] as? [[String: Any]])
            let text = Data(start.utf8)
            versions[0]["text"] = text.base64EncodedString()
            if bad == .withAnotherTextAndItsHash, case let .object(hash) = ICloudSync.fileValue(text), case let .string(sha)? = hash["sha256"] {
                versions[0]["value"] = ["sha256": sha]
            }
            root["versions"] = [versions[0]]
            return try JSONSerialization.data(withJSONObject: root)
        }
    }

    final class Seen: @unchecked Sendable { var texts: [String?] = [] }

    @Test func theCopyIsWrittenAfterTheFileHereAndTheUpload() throws {
        let pair = try JargonPair(Self.start)
        pair.bothSave(Self.start + "a\n", Self.start + "b\n")
        pair.sync(pair.a)
        let seen = Seen(), files = [pair.b.jargonURL, pair.cloudURL(.list)], cloud = pair.cloudURL(.settings)
        JargonFiles.watching({ url in
            guard url.lastPathComponent == "jargon-base.json" else { return }
            seen.texts += files.map { try? String(contentsOf: $0, encoding: .utf8) }
            let entry = try? ICloudSync.RemoteSettings.parse(Data(contentsOf: cloud)).entries[ICloudSync.jargonKey]
            seen.texts.append(entry?.value == ICloudSync.fileValue(Data((Self.start + "b\na\n").utf8)) ? "entry" : nil)
        }, { _ = pair.sync(pair.b) })
        #expect(seen.texts == [Self.start + "b\na\n", Self.start + "b\na\n", "entry"], "when the copy was written: \(seen.texts)")
    }

    enum AfterTheStop: String, CaseIterable, Sendable { case sameMac, otherMac, saveThenSameMac, saveThenOtherMac }

    @Test(arguments: JargonCrash.allCases, AfterTheStop.allCases)
    func aRunStoppedAtAnyWriteLosesNoLine(_ crash: JargonCrash, _ next: AfterTheStop) throws {
        let savedAfter = [.saveThenSameMac, .saveThenOtherMac].contains(next), otherMacRunsFirst = [.otherMac, .saveThenOtherMac].contains(next)
        let pair = try JargonPair(Self.start)
        pair.bothSave("one\nthree\na\n", "one\ntwo\nthree\nb\n")
        pair.sync(pair.a)
        let state = try Data(contentsOf: pair.b.engine.stateURL)
        let report = pair.b.syncStopped(crash, at: pair.tick())
        guard case .failed = report.outcome else { Issue.record("setup: the run wasn't stopped (\(report))"); return }
        #expect(try Data(contentsOf: pair.b.engine.stateURL) == state, "setup: the state was written")
        var want: Set<String> = ["one", "three", "a", "b"]
        if savedAfter {
            pair.save(pair.b.jargonText + "later on B\n", on: pair.b)
            pair.save(pair.a.jargonText + "later on A\n", on: pair.a)
            want.formUnion(["later on A", "later on B"])
        }
        for mac in otherMacRunsFirst ? [pair.a, pair.b, pair.a, pair.b] : [pair.b, pair.a, pair.b, pair.a] { pair.sync(mac) }
        #expect(pair.b.jargonItems == want.sorted(), "\(pair.b.jargonText.debugDescription)")
        pair.expectBoth(pair.b.jargonText)
    }

    @Test(arguments: JargonCrash.allCases)
    func theNextRunFinishesAStoppedOneWhileTheOtherMacSleeps(_ crash: JargonCrash) throws {
        let pair = try JargonPair(Self.start)
        pair.bothSave("one\nthree\na\n", "one\ntwo\nthree\nb\n")
        pair.sync(pair.a)
        _ = pair.b.syncStopped(crash, at: pair.tick())
        let report = pair.sync(pair.b)
        #expect(report.outcome == .synced, "\(report)")
        #expect(try pair.cloudText() == "one\nthree\nb\na\n" && pair.cloudEntry().value == ICloudSync.fileValue(Data(pair.b.jargonText.utf8)))
        pair.sync(pair.a)
        pair.expectBoth("one\nthree\nb\na\n")
    }

    @Test(arguments: JargonCrash.allCases, ["one\nthree\nb\n", "one\ntwo\nthree\nb\n"])
    func anUploadOfOneMacsChangeStoppedAtAnyWriteArrives(_ crash: JargonCrash, _ text: String) throws {
        let pair = try JargonPair(Self.start)
        pair.save(text, on: pair.b)
        _ = pair.b.syncStopped(crash, at: pair.tick())
        for mac in [pair.a, pair.b, pair.a, pair.b] { pair.sync(mac) }
        pair.expectBoth(text)
    }

    @Test func aListUploadedDuringTheRunIsNotReplaced() throws {
        let pair = try JargonPair(Self.start)
        pair.bothSave(Self.start + "a\n", Self.start + "b\n")
        Self.sync(pair.b, in: pair) { pair.sync(pair.a) }
        for mac in [pair.b, pair.a, pair.b] { pair.sync(mac) }
        #expect(pair.b.jargonItems == ["a", "b", "one", "three", "two"], "\(pair.b.jargonText.debugDescription)")
        pair.expectBoth(pair.b.jargonText)
    }

    static func sync(_ mac: ProbeMac, in pair: JargonPair, during: @escaping () -> Void) {
        var e = mac.engine
        let now = pair.tick(), once = Seen()
        e.now = { now }
        e.afterQuestionsRead = {
            guard once.texts.isEmpty else { return }
            once.texts = [""]
            during()
        }
        _ = e.run()
    }
}

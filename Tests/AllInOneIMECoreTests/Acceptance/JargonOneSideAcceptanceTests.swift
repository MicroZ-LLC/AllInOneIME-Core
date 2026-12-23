import AllInOneIMETestSupport
import Foundation
import Testing
@testable import AllInOneIMECore

@Suite
struct JargonOneSideAcceptanceTests {
    static let texts = [
        "one\r\ntwo\r\nthree\r\n", "one\ntwo\nthree", "one\r\ntwo\nthree\r\n\r\n\r\nfour", "\u{FEFF}one\ntwo\n", "one  \ntwo\t\nthree \n",
        "three\ntwo\none\n", "one\none\n\n\none\n", "", "\n\n  \n", "one\u{2028}two\u{0B}\nthree\n", "one\rtwo\rthree\r"
    ]

    @Test(arguments: texts, [-30.0, 30])
    func aListOnlyOneMacChangedArrivesByteForByteAndNothingGoesBack(_ text: String, _ otherClock: Double) throws {
        let pair = try JargonPair("one\ntwo\nthree\n")
        pair.save(text, on: pair.b)
        #expect(pair.sync(pair.b).uploaded == [ICloudSync.jargonKey])
        let entry = try pair.cloudEntry()
        let report = pair.a.sync(at: pair.tick().addingTimeInterval(otherClock * 60))
        #expect(report.jargonChanged && report.uploaded.isEmpty, "\(report)")
        #expect(try pair.cloudEntry() == entry)
        pair.expectBoth(text)
    }

    @Test(arguments: ["one\r\ntwo\r\nthree\r\n", "one\ntwo\nthree"])
    func onlyNewLineEndsArriveToo(_ start: String) throws {
        let pair = try JargonPair(start)
        for text in ["one\ntwo\nthree\n", start] {
            pair.save(text, on: pair.a)
            pair.sync(pair.a); pair.sync(pair.b)
            pair.expectBoth(text)
        }
    }

    @Test(.enabled(if: Quality079Permissions.hold, "this process reads a 000 file (root): the case can't be made"))
    func aFileThatCannotBeReadIsLeftOutOfTheRun() throws {
        let pair = try JargonPair("one\ntwo\n")
        pair.save("one\ntwo\na\n", on: pair.a)
        pair.sync(pair.a)
        let entry = try pair.cloudEntry()
        pair.save("one\ntwo\nb\n", on: pair.b)
        let fm = FileManager.default, path = pair.b.jargonURL.path
        try fm.setAttributes([.posixPermissions: 0o000], ofItemAtPath: path)
        let report = pair.sync(pair.b)
        try fm.setAttributes([.posixPermissions: 0o600], ofItemAtPath: path)
        #expect(report.waitingFor.contains(.jargon) && report.uploaded.isEmpty && !report.jargonChanged, "\(report)")
        #expect(pair.b.jargonText == "one\ntwo\nb\n")
        #expect(try pair.cloudEntry() == entry && pair.cloudText() == "one\ntwo\na\n")
    }

    @Test(arguments: [false, true])
    func aListStillComingDownLeavesBothFilesAlone(_ isPlaceholder: Bool) throws {
        let pair = try JargonPair("one\ntwo\n")
        let url = pair.cloudURL(.list), before = try Data(contentsOf: url)
        pair.save("one\ntwo\na\n", on: pair.a)
        pair.sync(pair.a)
        pair.save("one\ntwo\nb\n", on: pair.b)
        let placeholder = url.deletingLastPathComponent().appendingPathComponent(ICloudSyncFolder.placeholderName(of: ICloudSync.jargonFile))
        if isPlaceholder {
            try FileManager.default.removeItem(at: url)
            try Data().write(to: placeholder)
        } else {
            try before.write(to: url)
        }
        let entry = try pair.cloudEntry(), report = pair.sync(pair.b)
        #expect(report.waitingFor.contains(.jargon) && report.uploaded.isEmpty && !report.jargonChanged, "\(report)")
        #expect(pair.b.jargonText == "one\ntwo\nb\n")
        #expect(try pair.cloudEntry() == entry)
        #expect(isPlaceholder ? !FileManager.default.fileExists(atPath: url.path) : (try? Data(contentsOf: url)) == before)
    }

    @Test(arguments: [AIConfig.JSONValue.object(["sha256": .string("short")]), .string("one\ntwo\n"), .object(["sha512": .string("x")])])
    func anEntryThisVersionCannotReadReplacesNothing(_ value: AIConfig.JSONValue) throws {
        let pair = try JargonPair("one\ntwo\n")
        let url = pair.cloudURL(.settings), stamp = ICloudSync.Stamp(modified: pt(500), by: "newer-mac")
        try ICloudSync.RemoteSettings.parse(Data(contentsOf: url))
            .patched(with: [ICloudSync.jargonKey: ICloudSync.Entry(value: value, stamp: stamp)]).write(to: url)
        for _ in 0..<2 {
            let report = pair.sync(pair.b)
            #expect(report.uploaded.isEmpty && !report.jargonChanged && report.waitingFor.contains(.jargon), "\(report)")
            #expect(pair.b.jargonText == "one\ntwo\n")
            #expect(try pair.cloudEntry().value == value && pair.cloudText() == "one\ntwo\n")
        }
    }

    @Test(arguments: ["two\nthree\nb\n", "one\r\nb"])
    func aMissingFileTakesTheOtherMacsListAndRemovesNothing(_ text: String) throws {
        let pair = try JargonPair("one\ntwo\nthree\n")
        try FileManager.default.removeItem(at: pair.a.jargonURL)
        for _ in 0..<2 {
            #expect(pair.sync(pair.a).uploaded.isEmpty)
            #expect(try pair.cloudText() == "one\ntwo\nthree\n")
        }
        pair.save(text, on: pair.b)
        pair.sync(pair.b)
        #expect(pair.sync(pair.a).jargonChanged)
        pair.expectBoth(text)
    }

    @Test func aFileRemovedOnTheMacThatRunsFirstTakesNothingFromTheOther() throws {
        let pair = try JargonPair("one\ntwo\nthree\n")
        pair.save("one\ntwo\nthree\nb\n", on: pair.b)
        try FileManager.default.removeItem(at: pair.a.jargonURL)
        pair.sync(pair.a); pair.sync(pair.b); pair.sync(pair.a)
        pair.expectBoth("one\ntwo\nthree\nb\n")
    }

    @Test(arguments: [false, true])
    func anEarlierEntryThatComesBackIsReplacedByTheNewerList(_ itsListIsGone: Bool) throws {
        let pair = try JargonPair("one\n")
        pair.save("one\ntwo\n", on: pair.a)
        pair.sync(pair.a); pair.sync(pair.b)
        let settings = try Data(contentsOf: pair.cloudURL(.settings)), list = try Data(contentsOf: pair.cloudURL(.list))
        pair.save("one\nnew\n", on: pair.a)
        pair.sync(pair.a); pair.sync(pair.b)
        try settings.write(to: pair.cloudURL(.settings))
        try (itsListIsGone ? Data("another list\n".utf8) : list).write(to: pair.cloudURL(.list))
        let report = pair.sync(pair.a)
        #expect(report.uploaded.contains(ICloudSync.jargonKey) && report.outcome == .synced && !report.jargonChanged, "\(report)")
        pair.sync(pair.b)
        pair.expectBoth("one\nnew\n")
    }
}

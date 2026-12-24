import Foundation
import Testing
@testable import AllInOneIMECore

private final class OlderJargonMac {
    let folder: ICloudSyncFolder
    var text = ""
    private var synced = ""
    private var record: ICloudSync.Entry?

    init(_ folder: ICloudSyncFolder) { self.folder = folder }

    private func settings() throws -> ICloudSync.RemoteSettings {
        guard case let .data(data) = try folder.read(ICloudSync.settingsFile) else { return .init() }
        return try .parse(data)
    }

    func take() throws {
        guard let entry = try settings().entries[ICloudSync.jargonKey], case let .data(data) = try folder.read(ICloudSync.jargonFile) else { return }
        record = ICloudSync.Entry(value: entry.value, stamp: entry.stamp, base: entry.base)
        text = String(decoding: data, as: UTF8.self)
    }

    func upload(_ list: String, at date: Date) throws {
        text = list
        let entry = ICloudSync.Entry(value: ICloudSync.fileValue(Data(list.utf8)), stamp: .init(modified: date, by: "mac-0.7.8"),
                                     base: record.map { $0.base ?? $0.stamp })
        try folder.write(ICloudSync.jargonFile, Data(list.utf8))
        try folder.write(ICloudSync.settingsFile, settings().patched(with: [ICloudSync.jargonKey: entry]))
        record = entry
    }
}

@Suite(.serialized)
struct ICloudSyncJargonBaseTests {
    let world = ProbeWorld()
    let drive: URL
    let a: ProbeMac
    let b: ProbeMac

    init() {
        drive = world.drive("jargon-base")
        a = ProbeMac("base-A", in: world, drive: drive)
        b = ProbeMac("base-B", in: world, drive: drive)
    }

    func start(_ text: String) {
        a.jargon(text, at: pt(0))
        a.sync(at: pt(1)); b.sync(at: pt(2)); a.sync(at: pt(3))
        #expect(b.jargonText == text)
    }

    func expectSettled(_ text: String, from minute: Double) {
        let bytes = Data(text.utf8)
        #expect(a.jargonBytes == bytes, "A: \(a.jargonText.debugDescription)")
        #expect(b.jargonBytes == bytes, "B: \(b.jargonText.debugDescription)")
        for round in 0..<2 {
            #expect(a.sync(at: pt(minute + Double(round))).uploaded.isEmpty)
            #expect(b.sync(at: pt(minute + Double(round) + 0.5)).uploaded.isEmpty)
        }
        #expect(a.jargonBytes == bytes && b.jargonBytes == bytes)
    }

    func iCloudEntry() throws -> ICloudSync.Entry? {
        try ICloudSync.RemoteSettings.parse(Data(contentsOf: a.engine.folder.url.appendingPathComponent(ICloudSync.settingsFile)))
            .entries[ICloudSync.jargonKey]
    }

    @Test func bothChangesAreKeptAndTheOtherMacsLinesComeLast() {
        start("one\ntwo\nthree\n")
        a.jargon("one\nfrom-A\nthree\n", at: pt(10))
        b.jargon("from-B\none\ntwo\n", at: pt(11))
        a.sync(at: pt(12)); b.sync(at: pt(13)); a.sync(at: pt(14))
        expectSettled("from-B\none\nfrom-A\n", from: 15)
    }

    @Test func aLineBothChangedGivesBothVersions() {
        start("term = old\nlast")
        a.jargon("term = A\nlast", at: pt(10))
        b.jargon("term = B\nlast", at: pt(11))
        a.sync(at: pt(12)); b.sync(at: pt(13)); a.sync(at: pt(14))
        expectSettled("term = B\nlast\nterm = A\n", from: 15)
    }

    @Test func theOlderChangeWinsNothingWhenItRunsLast() {
        start("one\ntwo\n")
        b.jargon("one\ntwo\nfrom-B\n", at: pt(11))
        b.sync(at: pt(12))
        a.jargon("one\nfrom-A\n", at: pt(10))
        a.sync(at: pt(13)); b.sync(at: pt(14))
        expectSettled("one\nfrom-A\nfrom-B\n", from: 15)
    }

    @Test func aRemovalMadeWithoutSeeingTheLatestUploadStillCounts() throws {
        start("one\ntwo\n")
        let apart = world.path("jargon-base-apart")
        probeCopyDrive(drive, apart)
        b.use(drive: apart)
        a.jargon("one\ntwo\nfrom-A\n", at: pt(10))
        a.sync(at: pt(10))
        b.jargon("one\n", at: pt(11))
        b.sync(at: pt(11))
        probeCopyDrive(apart, drive)
        b.use(drive: drive)
        a.sync(at: pt(12)); b.sync(at: pt(13))
        expectSettled("one\nfrom-A\n", from: 14)
    }

    @Test(arguments: [nil, "{", "{\"format\": 99, \"versions\": []}"])
    func withoutAUsableCopyBothListsAreJoined(_ damaged: String?) throws {
        start("one\ntwo\n")
        let copy = b.engine.jargonCopyURL
        if let damaged { try Data(damaged.utf8).write(to: copy) } else { try FileManager.default.removeItem(at: copy) }
        a.jargon("one\nfrom-A\n", at: pt(10))
        b.jargon("one\ntwo\nfrom-B\n", at: pt(11))
        a.sync(at: pt(12)); b.sync(at: pt(13)); a.sync(at: pt(14))
        expectSettled("one\nfrom-A\ntwo\nfrom-B\n", from: 15)
    }

    @Test func theCopyIsPrivateAndGoesWithTheCategoryAndSync() throws {
        start("one\n")
        let copy = a.engine.jargonCopyURL
        #expect(try FileManager.default.attributesOfItem(atPath: copy.path)[.posixPermissions] as? Int == 0o600)
        a.edit(at: pt(4)) { $0.iCloudSync.jargon = false }
        a.sync(at: pt(5))
        #expect(!FileManager.default.fileExists(atPath: copy.path))
        a.edit(at: pt(6)) { $0.iCloudSync.jargon = true }
        a.sync(at: pt(7))
        #expect(FileManager.default.fileExists(atPath: copy.path))
        a.edit(at: pt(8)) { $0.iCloudSync.enabled = false }
        a.sync(at: pt(9))
        #expect(!FileManager.default.fileExists(atPath: copy.path))
    }

    @Test func version078ThatNeverSawALineDoesNotRemoveIt() throws {
        start("one\ntwo\n")
        let old = OlderJargonMac(a.engine.folder)
        try old.take()
        a.jargon("one\ntwo\nfrom-A\n", at: pt(10))
        a.sync(at: pt(10))
        try old.upload("one\ntwo\nfrom-old\n", at: pt(11))
        a.sync(at: pt(12)); b.sync(at: pt(13))
        expectSettled("one\ntwo\nfrom-A\nfrom-old\n", from: 14)
    }

    @Test func version078RemovesALineOfTheVersionItTook() throws {
        start("one\ntwo\n")
        a.jargon("one\ntwo\nthree\n", at: pt(9))
        a.sync(at: pt(9)); b.sync(at: pt(9.5))
        a.jargon("one\ntwo\nthree\nfrom-A\n", at: pt(10))
        a.sync(at: pt(10)); b.sync(at: pt(10.5))
        let old = OlderJargonMac(a.engine.folder)
        try old.take()
        #expect(old.text == a.jargonText)
        try old.upload("one\ntwo\nthree\n", at: pt(11))
        a.sync(at: pt(12)); b.sync(at: pt(13))
        expectSettled("one\ntwo\nthree\n", from: 14)
    }

    @Test func aMergeOverTheLimitStaysOutAndIsReported() {
        start("one\n")
        let half = JargonLibrary.maxFileBytes * 3 / 5
        let mine = "one\n" + String(repeating: "a", count: half) + "\n", theirs = "one\n" + String(repeating: "b", count: half) + "\n"
        a.jargon(mine, at: pt(10))
        b.jargon(theirs, at: pt(11))
        a.sync(at: pt(12))
        for minute in [13.0, 14] {
            let report = b.sync(at: pt(minute))
            #expect(report.refused[ICloudSync.jargonKey] == .outOfRange && report.uploaded.isEmpty && !report.jargonChanged)
        }
        a.sync(at: pt(15))
        #expect(a.jargonText == mine && b.jargonText == theirs)
        b.jargon("one\nshort\n", at: pt(16))
        #expect(b.sync(at: pt(17)).refused.isEmpty)
        a.sync(at: pt(18))
        #expect(a.jargonText == b.jargonText && b.jargonText.hasPrefix("one\nshort\n"))
    }

    enum CutShort: String, CaseIterable, Sendable { case beforeTheUpload, beforeTheFile, beforeTheCopy, beforeTheState }

    @Test(arguments: CutShort.allCases, [false, true])
    func aRunCutShortLosesNoLine(_ point: CutShort, _ editedAfter: Bool) throws {
        start("one\ntwo\n")
        a.jargon("one\nfrom-A\n", at: pt(10))
        b.jargon("one\ntwo\nfrom-B\n", at: pt(11))
        a.sync(at: pt(12))
        let folder = b.engine.folder.url
        let settings = folder.appendingPathComponent(ICloudSync.settingsFile), file = folder.appendingPathComponent(ICloudSync.jargonFile)
        let undone = [CutShort.beforeTheUpload: [settings, file, b.engine.jargonCopyURL, b.engine.stateURL],
                      .beforeTheFile: [file, b.engine.jargonCopyURL, b.engine.stateURL],
                      .beforeTheCopy: [b.engine.jargonCopyURL, b.engine.stateURL], .beforeTheState: [b.engine.stateURL]][point] ?? []
        let before = try undone.map { try Data(contentsOf: $0) }
        b.sync(at: pt(13))
        for (url, data) in zip(undone, before) { try data.write(to: url) }
        #expect(b.jargonText == "one\nfrom-B\nfrom-A\n")
        if editedAfter { b.jargon("one\nfrom-B\nfrom-A\nlater\n", at: pt(13.5)) }
        b.sync(at: pt(14)); a.sync(at: pt(15))
        expectSettled("one\nfrom-B\nfrom-A\n" + (editedAfter ? "later\n" : ""), from: 16)
    }

    @Test func aListOnlyOneMacChangedArrivesByteForByte() {
        start("one\r\ntwo\r\n")
        let text = "\u{FEFF}two\r\n\r\nnew\none"
        b.jargon(text, at: pt(10))
        b.sync(at: pt(11)); a.sync(at: pt(12))
        expectSettled(text, from: 13)
    }

    @Test func linesThatAreNotUTF8AreKeptApart() {
        let old = Data([0x61, 0x0A]), mine = old + Data([0xC4, 0xE3, 0x0A]), theirs = old + Data([0xBA, 0xC3, 0x0A])
        #expect(ICloudSync.jargonMerged(file: mine, old: old, new: theirs) == mine + Data([0xBA, 0xC3, 0x0A]))
        #expect(ICloudSync.joinedJargon(theirs, mine) == theirs + Data([0xC4, 0xE3, 0x0A]))
    }

    @Test func aRemovedLastLineWithoutALineEndGoesThoughALineWasAddedAfterIt() {
        #expect(ICloudSync.jargonMerged(file: Data("a\nb\nmine\n".utf8), old: Data("a\nb".utf8), new: Data("a\n".utf8)) == Data("a\nmine\n".utf8))
        #expect(ICloudSync.jargonMerged(file: Data("a\n".utf8), old: Data("a\nb".utf8), new: Data("a\nb\nnew\n".utf8)) == Data("a\nnew\n".utf8))
    }

    @Test func anUploadNamesTheVersionsItHolds() throws {
        start("one\n")
        a.jargon("one\ntwo\n", at: pt(10)); a.sync(at: pt(10)); b.sync(at: pt(11))
        b.jargon("one\ntwo\nthree\n", at: pt(12)); b.sync(at: pt(12))
        let entry = try #require(try iCloudEntry())
        #expect(entry.includes(.init(modified: pt(10), by: a.state.macID)) && !entry.includes(.init(modified: pt(11), by: a.state.macID)))
        #expect(entry.stamp == .init(modified: pt(12), by: b.state.macID))
    }

    @Test func aStampReadBackStaysTheSame() throws {
        for step in 0..<3000 {
            let first = ICloudSync.dateText(pt(0).addingTimeInterval(Double(step) * 1.0007))
            let read = try #require(ICloudSync.date(first))
            #expect(ICloudSync.dateText(read) == first)
        }
    }

    @Test(arguments: [false, true])
    func anUploadTheOtherMacNeverSawIsMergedThoughNothingChangedHere(_ linked: Bool) throws {
        start("one\ntwo\n")
        let url = a.dir.appendingPathComponent("jargon.txt"), target = a.dir.appendingPathComponent("target.txt")
        if linked {
            try FileManager.default.moveItem(at: url, to: target)
            try FileManager.default.createSymbolicLink(at: url, withDestinationURL: target)
        }
        let old = OlderJargonMac(a.engine.folder)
        try old.take()
        a.jargon("one\ntwo\nfrom-A\n", at: pt(10))
        a.sync(at: pt(10))
        try old.upload("two\n", at: pt(11))
        a.sync(at: pt(12)); b.sync(at: pt(13))
        expectSettled("two\nfrom-A\n", from: 14)
        #expect(!linked || (try? Data(contentsOf: target)) == Data("two\nfrom-A\n".utf8))
        #expect(!linked || (try? FileManager.default.destinationOfSymbolicLink(atPath: url.path)) == target.path)
    }
}

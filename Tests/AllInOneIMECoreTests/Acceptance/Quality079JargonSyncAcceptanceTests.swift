import AllInOneIMETestSupport
import Foundation
import Testing
@testable import AllInOneIMECore

/// Quality review 0.7.9, plan row 2 (outside review B4, the S part): the iCloud sync must tell a jargon list it cannot
/// read from one that is not there. A Mac joins sync while its own jargon.txt exists but cannot be read (permissions; a
/// dataless file in a synced folder the user picked). Missing, iCloud's list is the right one to take; unreadable, the
/// user's own list is still there and must not be replaced by iCloud's: either it stays as it is (jargon left out of the
/// run: the run says it waits, records nothing of the list, and the next run that can read it merges it) or it is moved
/// aside under a name in its folder. The rest of the run's work is done either way. Through the sync review's rig
/// (`ProbeWorld`, `ProbeMac`: each Mac's own files, one shared temporary "iCloud Drive").
@Suite(.serialized)
struct Quality079JargonSyncAcceptanceTests {
    static let sync = ICloudSyncSettings(enabled: true, hiddenWords: true)

    @Test(.enabled(if: Quality079Permissions.hold, "this process reads a 000 file (root): the case can't be made"))
    func aJoiningMacNeverReplacesAJargonListItCouldNotRead() throws {
        // Failed before the fix: ICloudSyncEngine.swift read the list with `try?`, so unreadable was the same as missing;
        // in a join iCloud's list came in (ICloudSync.swift:524-535) and was written over the file.
        let world = ProbeWorld()
        let drive = world.drive("quality079-jargon")
        let b = ProbeMac("q079-B", in: world, drive: drive) { $0.iCloudSync = Self.sync }
        b.jargon("from-B\n", at: pt(0))
        b.edit(at: pt(0)) { $0.redaction.customWords = ["Quokkacorp"] }
        b.sync(at: pt(1))
        let a = ProbeMac("q079-A", in: world, drive: drive) { $0.iCloudSync = Self.sync }
        let url = a.dir.appendingPathComponent("jargon.txt")
        let mine = Data("mine-on-A: a term only this Mac has\n".utf8)
        try mine.write(to: url)
        probeTouch(url, pt(-10))
        try FileManager.default.setAttributes([.posixPermissions: 0o000], ofItemAtPath: url.path)
        try #require(!FileManager.default.isReadableFile(atPath: url.path), "setup: the 000 file is readable")

        let report = a.sync(at: pt(2))
        Quality079StoresAcceptanceTests.Place.allowAll(in: a.dir)
        let names = ((try? FileManager.default.contentsOfDirectory(atPath: a.dir.path)) ?? []).sorted()
        let kept = names.contains { (try? Data(contentsOf: a.dir.appendingPathComponent($0))) == mine }
        #expect(kept, "A's own jargon list, unreadable for a moment, was replaced by iCloud's (\(report.outcome); \(names))")
        // The rest of the run's work is done: B's hidden word arrives.
        #expect(a.hidden.contains("Quokkacorp"), "the unreadable list kept the rest of the join from A (\(a.hidden))")
        guard (try? Data(contentsOf: url)) == mine else { return }  // set aside instead: nothing more to ask of the run
        // Left in place: the run says so, and records nothing of the list.
        #expect(report.outcome == .waiting && report.waitingFor.contains(.jargon),
                "the list was left out, but the run says \(report.outcome), waiting for \(report.waitingFor)")
        #expect(a.state.entries[ICloudSync.jargonKey] == nil && !a.state.joined.contains(.jargon),
                "the list was left out, but the record says it synced")
        // Readable again: the next run merges it, and B gets A's term.
        let next = a.sync(at: pt(3))
        b.sync(at: pt(4))
        #expect(next.outcome == .synced, "the next run, with the list readable, \(next.outcome)")
        #expect(a.jargonText.contains("mine-on-A") && a.jargonText.contains("from-B"), "A: \(a.jargonText)")
        #expect(b.jargonText.contains("mine-on-A"), "B: \(b.jargonText)")
    }

    /// The control: a Mac with no list takes iCloud's.
    @Test func aJoiningMacWithNoJargonListTakesICloudsList() throws {
        let world = ProbeWorld()
        let drive = world.drive("quality079-jargon-missing")
        let b = ProbeMac("q079-B", in: world, drive: drive) { $0.iCloudSync = Self.sync }
        b.jargon("from-B\n", at: pt(0))
        b.sync(at: pt(1))
        let a = ProbeMac("q079-A", in: world, drive: drive) { $0.iCloudSync = Self.sync }
        let report = a.sync(at: pt(2))
        #expect(a.jargonText == "from-B\n", "the control: a Mac with no list takes iCloud's (\(report.outcome))")
    }
}

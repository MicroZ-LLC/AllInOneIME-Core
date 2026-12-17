import AllInOneIMETestSupport
import Foundation
import Testing
@testable import AllInOneIMECore

/// Quality review 0.7.9, plan row 2 (outside review B4, the S part): the iCloud sync must tell a jargon list it cannot
/// read from one that is not there. A Mac joins sync while its own jargon.txt exists but cannot be read (permissions; a
/// dataless file in a synced folder the user picked). Missing, iCloud's list is the right one to take; unreadable, the
/// user's own list is still there and must not be replaced by iCloud's: either it stays as it is (jargon left out of the
/// run) or it is moved aside under a name in its folder. The test accepts both and rejects the loss. Through the sync
/// review's rig (`ProbeWorld`, `ProbeMac`: each Mac's own files, one shared temporary "iCloud Drive").
@Suite(.serialized)
struct Quality079JargonSyncAcceptanceTests {
    enum Local: String, CaseIterable, Sendable, CustomTestStringConvertible {
        /// jargon.txt is there with the user's list, but cannot be read (permissions 000).
        case unreadable
        /// No jargon.txt: the control. iCloud's list is taken.
        case missing
        var testDescription: String { rawValue }
    }

    @Test(arguments: Local.allCases)
    func aJoiningMacNeverReplacesAJargonListItCouldNotRead(_ local: Local) throws {
        // Fails today: ICloudSyncEngine.swift:176 reads the list with `try?`, so unreadable is the same as missing; in a
        // join iCloud's list then comes in (ICloudSync.swift:524-535) and ICloudSyncEngine.swift:331-332 writes it over.
        let world = ProbeWorld()
        let drive = world.drive("quality079-jargon")
        let b = ProbeMac("q079-B", in: world, drive: drive)
        b.jargon("from-B\n", at: pt(0))
        b.sync(at: pt(1))
        let a = ProbeMac("q079-A", in: world, drive: drive)
        let url = a.dir.appendingPathComponent("jargon.txt")
        let mine = Data("mine-on-A: a term only this Mac has\n".utf8)
        if local == .unreadable {
            try mine.write(to: url)
            probeTouch(url, pt(-10))
            try FileManager.default.setAttributes([.posixPermissions: 0o000], ofItemAtPath: url.path)
            if FileManager.default.isReadableFile(atPath: url.path) { return }  // root reads a 000 file: can't be made
        }
        let report = a.sync(at: pt(2))
        Quality079StoresAcceptanceTests.Place.allowAll(in: a.dir)
        switch local {
        case .unreadable:
            let names = ((try? FileManager.default.contentsOfDirectory(atPath: a.dir.path)) ?? []).sorted()
            let kept = names.contains { (try? Data(contentsOf: a.dir.appendingPathComponent($0))) == mine }
            #expect(kept, "A's own jargon list, unreadable for a moment, was replaced by iCloud's (\(report.outcome); \(names))")
        case .missing:
            #expect(a.jargonText == "from-B\n", "the control: a Mac with no list takes iCloud's (\(report.outcome))")
        }
    }
}

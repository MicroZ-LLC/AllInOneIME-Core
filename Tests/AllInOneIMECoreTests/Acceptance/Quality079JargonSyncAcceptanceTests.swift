import AllInOneIMETestSupport
import Foundation
import Testing
@testable import AllInOneIMECore

@Suite(.serialized)
struct Quality079JargonSyncAcceptanceTests {
    static let sync = ICloudSyncSettings(enabled: true, hiddenWords: true)

    @Test(.enabled(if: Quality079Permissions.hold, "this process reads a 000 file (root): the case can't be made"))
    func aJoiningMacNeverReplacesAJargonListItCouldNotRead() throws {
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
        #expect(a.hidden.contains("Quokkacorp"), "the unreadable list kept the rest of the join from A (\(a.hidden))")
        guard (try? Data(contentsOf: url)) == mine else { return }
        #expect(report.outcome == .waiting && report.waitingFor.contains(.jargon),
                "the list was left out, but the run says \(report.outcome), waiting for \(report.waitingFor)")
        #expect(a.state.entries[ICloudSync.jargonKey] == nil && !a.state.joined.contains(.jargon),
                "the list was left out, but the record says it synced")
        let next = a.sync(at: pt(3))
        b.sync(at: pt(4))
        #expect(next.outcome == .synced, "the next run, with the list readable, \(next.outcome)")
        #expect(a.jargonText.contains("mine-on-A") && a.jargonText.contains("from-B"), "A: \(a.jargonText)")
        #expect(b.jargonText.contains("mine-on-A"), "B: \(b.jargonText)")
    }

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

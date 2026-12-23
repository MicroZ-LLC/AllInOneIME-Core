import AllInOneIMETestSupport
import Foundation
import Testing
@testable import AllInOneIMECore

@Suite
struct JargonPrivateCopyAcceptanceTests {
    private func mode(_ url: URL) throws -> Int? {
        try FileManager.default.attributesOfItem(atPath: url.path)[.posixPermissions] as? Int
    }

    private func copies(under root: URL) -> [String] {
        let files = FileManager.default.enumerator(at: root, includingPropertiesForKeys: nil)?.compactMap { $0 as? URL } ?? []
        return files.map(\.lastPathComponent).filter { $0.contains("jargon-base") }
    }

    @Test func onlyThisMacsUserCanReadTheCopy() throws {
        let pair = try JargonPair("one\n")
        let folder = pair.b.dir.appendingPathComponent("AllInOneIME/iCloudSync")
        pair.b.engine.stateURL = folder.appendingPathComponent("state.json")
        pair.sync(pair.b)
        let copy = JargonPair.copyURL(pair.b)
        #expect(try mode(copy) == 0o600 && mode(folder) == 0o700)
        try FileManager.default.setAttributes([.posixPermissions: 0o644], ofItemAtPath: copy.path)
        pair.save("one\nb\n", on: pair.b)
        pair.sync(pair.b)
        #expect(try mode(copy) == 0o600, "a copy others could read is narrowed when it is written again")
    }

    @Test func theCopyNeverGoesToICloud() throws {
        let pair = try JargonPair("one\nsecret-term\n")
        let encoded = Data("one\nsecret-term\n".utf8).base64EncodedString()
        try #require(try String(contentsOf: JargonPair.copyURL(pair.a), encoding: .utf8).contains(encoded), "setup: the copy holds the list")
        pair.save("one\n", on: pair.a)
        for mac in [pair.a, pair.b, pair.a] { pair.sync(mac) }
        #expect(copies(under: pair.drive).isEmpty)
        for name in probeFiles(pair.drive) {
            let text = String(decoding: try Data(contentsOf: pair.drive.appendingPathComponent("AllInOneIME/" + name)), as: UTF8.self)
            #expect(!text.contains("secret-term") && !text.contains(encoded), "\(name) holds a removed line")
        }
    }

    enum Ending: String, CaseIterable, Sendable { case syncOff, categoryOff, forgotten }

    @Test(arguments: Ending.allCases, [false, true])
    func theCopyIsGoneAfterwardsAndTheListsMeetAgainWithoutLoss(_ ending: Ending, _ iCloudIsAway: Bool) throws {
        let pair = try JargonPair("one\ntwo\n")
        let copy = JargonPair.copyURL(pair.b), fm = FileManager.default
        try #require(fm.fileExists(atPath: copy.path), "setup: there is a copy")
        if iCloudIsAway, ending != .categoryOff { pair.b.use(drive: pair.world.root.appendingPathComponent("nowhere/drive")) }
        switch ending {
        case .syncOff: pair.b.edit(at: pair.tick()) { $0.iCloudSync.enabled = false }
        case .categoryOff: pair.b.edit(at: pair.tick()) { $0.iCloudSync.jargon = false }
        case .forgotten: pair.b.engine.forget()
        }
        if ending != .forgotten { pair.sync(pair.b) }
        #expect(copies(under: pair.b.dir).isEmpty, "after \(ending)")
        pair.b.use(drive: pair.drive)
        pair.bothSave("one\ntwo\na\n", "one\ntwo\nb\n")
        pair.sync(pair.a)
        pair.b.edit(at: pair.tick()) { ($0.iCloudSync.enabled, $0.iCloudSync.jargon) = (true, true) }
        pair.sync(pair.b); pair.sync(pair.a)
        #expect(pair.b.jargonItems == ["a", "b", "one", "two"], "\(pair.b.jargonText.debugDescription)")
        pair.expectBoth(pair.b.jargonText)
        #expect(fm.fileExists(atPath: copy.path))
    }

    @Test func theCopyStaysBesideTheStateWhileTheListWaits() throws {
        let pair = try JargonPair("one\ntwo\n")
        let copy = try Data(contentsOf: JargonPair.copyURL(pair.b)), before = try Data(contentsOf: pair.cloudURL(.list))
        pair.save("one\ntwo\na\n", on: pair.a)
        pair.sync(pair.a)
        try before.write(to: pair.cloudURL(.list))
        #expect(pair.sync(pair.b).waitingFor.contains(.jargon))
        #expect(try Data(contentsOf: JargonPair.copyURL(pair.b)) == copy)
    }

    @Test func aCopyThatCannotBeWrittenKeepsSyncGoing() throws {
        let pair = try JargonPair("one\ntwo\n")
        pair.bothSave("one\ntwo\na\n", "one\ntwo\nb\n")
        pair.sync(pair.a)
        let report = JargonFiles.watching({ if $0.lastPathComponent == "jargon-base.json" { throw JargonFiles.Stopped() } }, { pair.sync(pair.b) })
        #expect(report.outcome == .synced)
        pair.bothSave("one\ntwo\na\na2\n", "one\ntwo\nb\na\nb2\n")
        pair.sync(pair.a); pair.sync(pair.b); pair.sync(pair.a)
        #expect(pair.b.jargonItems == ["a", "a2", "b", "b2", "one", "two"], "\(pair.b.jargonText.debugDescription)")
        pair.expectBoth(pair.b.jargonText)
    }
}

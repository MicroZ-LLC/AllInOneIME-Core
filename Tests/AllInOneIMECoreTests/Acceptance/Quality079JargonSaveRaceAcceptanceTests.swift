import AllInOneIMETestSupport
import Foundation
import Testing
@testable import AllInOneIMECore

struct JargonRace {
    static let sync = ICloudSyncSettings(enabled: true, hiddenWords: true)
    let world = ProbeWorld()
    let a: ProbeMac
    let b: ProbeMac

    init(base: String, incoming: String) throws {
        let drive = world.drive("jargon-race")
        b = ProbeMac("race-B", in: world, drive: drive) { $0.iCloudSync = Self.sync }
        b.jargon(base, at: pt(0))
        b.sync(at: pt(1))
        a = ProbeMac("race-A", in: world, drive: drive) { $0.iCloudSync = Self.sync }
        a.sync(at: pt(2))
        b.sync(at: pt(3))
        try #require(a.jargonBytes == Data(base.utf8), "setup: A didn't take the list both Macs start from")
        b.jargon(incoming, at: pt(4))
        b.edit(at: pt(4)) { $0.redaction.customWords = ["Quokkacorp"] }
        let up = b.sync(at: pt(5))
        try #require(up.uploaded.contains(ICloudSync.jargonKey), "setup: B's list didn't go up (\(up.uploaded))")
    }

    func rounds() {
        for i in 0..<3 {
            a.sync(at: pt(7 + 2 * Double(i)))
            b.sync(at: pt(8 + 2 * Double(i)))
        }
    }
}

final class RaceWindow: @unchecked Sendable {
    var opened = 0
}

extension ProbeMac {
    var jargonURL: URL { dir.appendingPathComponent("jargon.txt") }
    var jargonBytes: Data? { try? Data(contentsOf: jargonURL) }
    var jargonLines: Set<String> { Self.lines(jargonBytes) }
    static func lines(_ data: Data?) -> Set<String> {
        guard let data else { return [] }
        let text = String(decoding: data, as: UTF8.self)
        return Set(text.split(whereSeparator: { $0 == "\n" || $0 == "\r\n" }).map {
            $0.trimmingCharacters(in: CharacterSet.whitespacesAndNewlines.union(CharacterSet(charactersIn: "\u{FEFF}")))
        }.filter { !$0.isEmpty })
    }

    func save(_ text: String, at: Date, atomic: Bool = false) {
        recordIfThrown { try Data(text.utf8).write(to: jargonURL, options: atomic ? .atomic : []) }
        probeTouch(jargonURL, at)
    }

    @discardableResult
    func syncRacing(at: Date, first: Bool = true, window: RaceWindow = RaceWindow(),
                    _ during: @escaping () -> Void) -> ICloudSyncEngine.Report {
        var e = engine
        e.now = { at }
        e.writeConfig = { config, old, keys, url in
            window.opened += 1
            if first { during() }
            let written = try ICloudSync.writeConfig(config, readAs: old, keys: keys, at: url)
            if !first { during() }
            return written
        }
        return e.run()
    }

    func fileIdentity() -> [String]? {
        guard let attributes = try? FileManager.default.attributesOfItem(atPath: jargonURL.path) else { return nil }
        return ["\(attributes[.systemFileNumber] ?? "?")", "\(attributes[.modificationDate] ?? "?")"]
    }
}

@Suite(.serialized)
struct Quality079JargonSaveRaceAcceptanceTests {

    @Test func aSaveDuringARunThatTakesANewerListKeepsTheSavedLines() throws {
        let race = try JargonRace(base: "alpha\nbeta\n", incoming: "alpha\nbeta\ngamma-from-B\n")
        let window = RaceWindow()
        race.a.syncRacing(at: pt(6), window: window) { race.a.save("alpha\nbeta\ndelta-from-A\n", at: pt(6)) }
        try #require(window.opened == 1, "setup: A's run never wrote its config, so nothing was saved in the window")
        #expect(race.a.jargonLines.contains("delta-from-A"),
                "the run replaced the line the user saved during it: \(race.a.jargonText.debugDescription)")
        race.rounds()
        for mac in [race.a, race.b] {
            #expect(mac.jargonLines == ["alpha", "beta", "gamma-from-B", "delta-from-A"],
                    "\(mac.name) after three rounds: \(mac.jargonText.debugDescription)")
        }
        #expect(race.a.jargonBytes == race.b.jargonBytes, "the Macs don't agree: A \(race.a.jargonText.debugDescription), B \(race.b.jargonText.debugDescription)")
    }

    @Test func aSaveDuringAJoinsMergeKeepsTheSavedLines() throws {
        let world = ProbeWorld()
        let drive = world.drive("jargon-race-join")
        let b = ProbeMac("race-B", in: world, drive: drive) { $0.iCloudSync = JargonRace.sync }
        b.jargon("shared\nfrom-B\n", at: pt(0))
        b.edit(at: pt(0)) { $0.redaction.customWords = ["Quokkacorp"] }
        b.sync(at: pt(1))
        let a = ProbeMac("race-A", in: world, drive: drive) { $0.iCloudSync = JargonRace.sync }
        a.jargon("mine-1\nshared\n", at: pt(0))
        let window = RaceWindow()
        a.syncRacing(at: pt(2), window: window) { a.save("mine-1\nshared\nmine-2\n", at: pt(2)) }
        try #require(window.opened == 1, "setup: A's join never wrote its config, so nothing was saved in the window")
        #expect(a.jargonLines.isSuperset(of: ["mine-1", "mine-2"]), "the join replaced the user's save: \(a.jargonText.debugDescription)")
        for i in 0..<3 {
            b.sync(at: pt(3 + 2 * Double(i)))
            a.sync(at: pt(4 + 2 * Double(i)))
        }
        b.sync(at: pt(9))
        for mac in [a, b] {
            #expect(mac.jargonLines == ["mine-1", "mine-2", "shared", "from-B"], "\(mac.name): \(mac.jargonText.debugDescription)")
        }
        #expect(a.jargonBytes == b.jargonBytes, "the Macs don't agree: A \(a.jargonText.debugDescription), B \(b.jargonText.debugDescription)")
    }

    @Test func aLineRemovedOnTheOtherMacGoesAndTheSavedLineStays() throws {
        let race = try JargonRace(base: "alpha\nbeta\ncharlie\n", incoming: "alpha\ncharlie\n")
        let window = RaceWindow()
        race.a.syncRacing(at: pt(6), window: window) { race.a.save("alpha\nbeta\ncharlie\ndelta-from-A\n", at: pt(6)) }
        try #require(window.opened == 1, "setup: no window")
        #expect(race.a.jargonLines.contains("delta-from-A"), "the run replaced the user's save: \(race.a.jargonText.debugDescription)")
        race.rounds()
        for mac in [race.a, race.b] {
            #expect(mac.jargonLines == ["alpha", "charlie", "delta-from-A"],
                    "\(mac.name): B's removal of beta applies, A's added line stays: \(mac.jargonText.debugDescription)")
        }
        #expect(race.a.jargonBytes == race.b.jargonBytes, "the Macs don't agree")
    }

    @Test func aLineTheUserRemovedInTheSaveStaysRemoved() throws {
        let race = try JargonRace(base: "alpha\nbeta\ncharlie\n", incoming: "alpha\nbeta\ncharlie\ngamma-from-B\n")
        let window = RaceWindow()
        race.a.syncRacing(at: pt(6), window: window) { race.a.save("alpha\nbeta\necho-from-A\n", at: pt(6), atomic: true) }
        try #require(window.opened == 1, "setup: no window")
        #expect(race.a.jargonLines.contains("echo-from-A") && !race.a.jargonLines.contains("charlie"),
                "the run replaced the user's save: \(race.a.jargonText.debugDescription)")
        race.rounds()
        for mac in [race.a, race.b] {
            #expect(mac.jargonLines == ["alpha", "beta", "echo-from-A", "gamma-from-B"],
                    "\(mac.name): the user's removal of charlie stays, B's gamma comes in: \(mac.jargonText.debugDescription)")
        }
        #expect(race.a.jargonBytes == race.b.jargonBytes, "the Macs don't agree")
    }

    @Test func aSaveEqualToTheIncomingListIsNotWrittenAgainNorSentBack() throws {
        let incoming = "alpha\nbeta\ngamma-from-B\n"
        let race = try JargonRace(base: "alpha\nbeta\n", incoming: incoming)
        var saved: [String]?
        let window = RaceWindow()
        let report = race.a.syncRacing(at: pt(6), window: window) {
            race.a.save(incoming, at: pt(6))
            saved = race.a.fileIdentity()
        }
        try #require(window.opened == 1 && saved != nil, "setup: no window")
        #expect(race.a.jargonBytes == Data(incoming.utf8), "A: \(race.a.jargonText.debugDescription)")
        #expect(race.a.fileIdentity() == saved && !report.jargonChanged,
                "the run wrote the file the user had just saved (before \(saved ?? []), after \(race.a.fileIdentity() ?? []))")
        #expect(!report.uploaded.contains(ICloudSync.jargonKey), "the run sent the list back: \(report.uploaded)")
        for i in 0..<3 {
            for (mac, at) in [(race.a, pt(7 + 2 * Double(i))), (race.b, pt(8 + 2 * Double(i)))] {
                let next = mac.sync(at: at)
                #expect(!next.jargonChanged && !next.uploaded.contains(ICloudSync.jargonKey),
                        "\(mac.name), round \(i + 1): the list moved again (changed \(next.jargonChanged), up \(next.uploaded))")
            }
        }
        #expect(race.a.jargonBytes == Data(incoming.utf8) && race.b.jargonBytes == Data(incoming.utf8), "the Macs don't hold B's list")
    }

    @Test func aListDeletedDuringAJoinIsNotWrittenBackFromTheOlderRead() throws {
        let world = ProbeWorld()
        let drive = world.drive("jargon-race-deleted")
        let b = ProbeMac("race-B", in: world, drive: drive) { $0.iCloudSync = JargonRace.sync }
        b.jargon("from-B\n", at: pt(0))
        b.edit(at: pt(0)) { $0.redaction.customWords = ["Quokkacorp"] }
        b.sync(at: pt(1))
        let a = ProbeMac("race-A", in: world, drive: drive) { $0.iCloudSync = JargonRace.sync }
        a.jargon("mine-on-A\n", at: pt(0))
        let window = RaceWindow()
        a.syncRacing(at: pt(2), window: window) { try? FileManager.default.removeItem(at: a.jargonURL) }
        try #require(window.opened == 1, "setup: no window")
        #expect(!a.jargonLines.contains("mine-on-A"), "the run wrote back the list the user deleted: \(a.jargonText.debugDescription)")
        for i in 0..<3 {
            b.sync(at: pt(3 + 2 * Double(i)))
            a.sync(at: pt(4 + 2 * Double(i)))
        }
        #expect(!b.jargonLines.contains("mine-on-A"), "B got the deleted list's line: \(b.jargonText.debugDescription)")
        #expect(a.jargonBytes == Data("from-B\n".utf8), "A after three rounds: \(a.jargonText.debugDescription)")
    }

    @Test(.enabled(if: Quality079Permissions.hold, "this process reads a 000 file (root): the case can't be made"))
    func aListMadeUnreadableDuringARunIsNotReplaced() throws {
        let race = try JargonRace(base: "alpha\nbeta\n", incoming: "alpha\nbeta\ngamma-from-B\n")
        let a = race.a
        defer { Quality079StoresAcceptanceTests.Place.allowAll(in: a.dir) }
        let mine = Data("alpha\nbeta\ndelta-from-A\n".utf8)
        let window = RaceWindow()
        a.syncRacing(at: pt(6), window: window) {
            a.save("alpha\nbeta\ndelta-from-A\n", at: pt(6))
            try? FileManager.default.setAttributes([.posixPermissions: 0o000], ofItemAtPath: a.jargonURL.path)
        }
        try #require(window.opened == 1, "setup: no window")
        Quality079StoresAcceptanceTests.Place.allowAll(in: a.dir)
        let names = ((try? FileManager.default.contentsOfDirectory(atPath: a.dir.path)) ?? []).sorted()
        let kept = names.contains { (try? Data(contentsOf: a.dir.appendingPathComponent($0))) == mine }
        #expect(kept, "the unreadable list the user had just saved was replaced (\(names)): \(a.jargonText.debugDescription)")
        guard a.jargonBytes == mine else { return }
        race.rounds()
        #expect(a.jargonLines.contains("delta-from-A") && race.b.jargonLines.contains("delta-from-A"),
                "readable again, the saved line: A \(a.jargonText.debugDescription), B \(race.b.jargonText.debugDescription)")
        #expect(a.jargonBytes == race.b.jargonBytes, "the Macs don't agree")
    }

    @Test func aRunWithNoSaveWritesTheIncomingListAsToday() throws {
        let incoming = "\u{FEFF}cafe\u{301}\r\nna\u{EF}ve\r\nlast-no-newline"
        let race = try JargonRace(base: "alpha\n", incoming: incoming)
        let window = RaceWindow()
        let report = race.a.syncRacing(at: pt(6), window: window) {}
        try #require(window.opened == 1, "setup: no window")
        #expect(race.a.jargonBytes == Data(incoming.utf8) && report.jargonChanged,
                "A: \(race.a.jargonText.debugDescription), changed \(report.jargonChanged)")
        race.rounds()
        #expect(race.a.jargonBytes == Data(incoming.utf8) && race.b.jargonBytes == Data(incoming.utf8), "the list moved")
    }

    @Test func theSavedLinesKeepTheirBytes() throws {
        let base = "\u{FEFF}cafe\u{301}\r\nalpha\r\n"
        let race = try JargonRace(base: base, incoming: base + "gamma-from-B\r\n")
        let saved = base + "na\u{EF}ve-from-A\r\nde\u{301}lta-from-A\r\n"
        let window = RaceWindow()
        race.a.syncRacing(at: pt(6), window: window) { race.a.save(saved, at: pt(6)) }
        try #require(window.opened == 1, "setup: no window")
        try Self.expectKeptBytes(race.a, "after the run")
        let (savedLines, incomingLine) = (Self.linesWithTheirEnds(Data(saved.utf8)), Data("gamma-from-B\r\n".utf8))
        #expect(Self.linesWithTheirEnds(race.a.jargonBytes).filter { $0 != incomingLine } == savedLines,
                "after the run, line by line with its end: \(race.a.jargonText.debugDescription)")
        race.rounds()
        try Self.expectKeptBytes(race.a, "after three rounds")
        let kept = Self.linesWithTheirEnds(race.a.jargonBytes)
        #expect(kept.count == savedLines.count + 1 && Set(kept) == Set(savedLines + [incomingLine]),
                "after three rounds, line by line with its end: \(race.a.jargonText.debugDescription)")
        #expect(race.a.jargonBytes == race.b.jargonBytes, "the Macs don't agree")
    }

    static func linesWithTheirEnds(_ data: Data?) -> [Data] {
        var lines: [Data] = []
        var line = Data()
        for byte in data ?? Data() {
            line.append(byte)
            guard byte == UInt8(ascii: "\n") else { continue }
            lines.append(line)
            line = Data()
        }
        return line.isEmpty ? lines : lines + [line]
    }

    static func expectKeptBytes(_ mac: ProbeMac, _ when: String) throws {
        let data = mac.jargonBytes ?? Data()
        let shown = String(decoding: data, as: UTF8.self).debugDescription
        for line in ["na\u{EF}ve-from-A", "de\u{301}lta-from-A"] {
            #expect(data.range(of: Data((line + "\r\n").utf8)) != nil, "\(when): the saved line \(line.debugDescription) isn't there byte for byte: \(shown)")
        }
        #expect(data.starts(with: [0xEF, 0xBB, 0xBF]) && Self.count(of: [0xEF, 0xBB, 0xBF], in: data) == 1,
                "\(when): the BOM isn't once at the start: \(shown)")
        #expect(data.range(of: Data("cafe\u{301}\r\n".utf8)) != nil && data.range(of: Data("caf\u{E9}".utf8)) == nil,
                "\(when): the NFD line was changed: \(shown)")
        #expect(data.range(of: Data("nai\u{308}ve".utf8)) == nil && data.range(of: Data("de\u{301}lta".utf8)) != nil,
                "\(when): a line's normal form was changed: \(shown)")
    }

    static func count(of needle: [UInt8], in data: Data) -> Int {
        var count = 0
        var from = data.startIndex
        while let found = data.range(of: Data(needle), in: from..<data.endIndex) {
            count += 1
            from = found.upperBound
        }
        return count
    }
}

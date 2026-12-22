import AllInOneIMETestSupport
import Foundation
import Testing
@testable import AllInOneIMECore

@Suite
struct SyncRemovedTextAcceptanceTests {
    private enum Away: String, CaseIterable, Sendable { case noICloud, syncOff, hiddenWordsOff }

    private static func arrivals(_ key: String, in drive: URL) -> [String] {
        guard case let .object(times)? = SyncDriveText.entry(key, in: drive)?["arrivals"] else { return [] }
        return times.keys.sorted()
    }

    @Test(arguments: Away.allCases, [false, true])
    private func aHiddenWordThatArrivedLateLeavesNoTextWhenItIsRemoved(_ away: Away, _ otherRemoves: Bool) throws {
        let secret = "Xylophqor", what = "\(away.rawValue), removed on \(otherRemoves ? "the other Mac" : "the Mac that added it")"
        let p = SyncedPair(.hiddenWords, "text-late")
        try #require(p.ready, "setup: \(p.report)")
        let nowhere = p.world.root.appendingPathComponent("nowhere/drive")
        p.b.use(drive: nowhere)
        p.b.edit(at: pt(10)) { $0.redaction.customWords.append(secret) }
        p.b.sync(at: pt(10.5))
        p.b.use(drive: p.drive)
        p.a.edit(at: pt(15)) { $0.redaction.customWords.append("Dune") }
        p.a.sync(at: pt(15.5))
        SyncDriveText.rounds([p.b, p.a], from: 20, count: 2)
        try #require(p.both(secret), "setup \(what): \(p.report)")
        try #require(Self.arrivals(ICloudSync.hiddenWordsKey, in: p.drive).contains(secret.lowercased()), "setup \(what): it has an arrival time")
        let remover = otherRemoves ? p.a : p.b
        func switching(_ on: Bool, at minute: Double) {
            switch away {
            case .noICloud: remover.use(drive: on ? p.drive : nowhere)
            case .syncOff: remover.edit(at: pt(minute)) { $0.iCloudSync.enabled = on }
            case .hiddenWordsOff: remover.edit(at: pt(minute)) { $0.iCloudSync.hiddenWords = on }
            }
            remover.sync(at: pt(minute + 0.2))
        }
        switching(false, at: 29)
        remover.edit(at: pt(30)) { $0.redaction.customWords.removeAll { $0 == secret } }
        for run in 0..<2 {
            remover.sync(at: pt(30.5 + Double(run)))
            expectProbe(!SyncDriveText.state(remover).contains(secret.lowercased()), "\(what), run \(run + 1) while away: not in its state.json")
        }
        switching(true, at: 40)
        SyncDriveText.rounds([p.a, p.b], from: 41, count: 2)
        expectProbe(p.neither(secret) && p.both("Dune"), "\(what): removed on both (\(p.report))")
        expectProbe(!SyncDriveText.everyFile(under: p.drive).contains(secret.lowercased()), "\(what): nowhere in iCloud")
        for mac in [p.a, p.b] {
            expectProbe(!SyncDriveText.state(mac).contains(secret.lowercased()), "\(what): not in \(mac.name)'s state.json")
        }
        SyncDriveText.expectQuietAndEqual(.hiddenWords, [p.a, p.b], at: 50, what)
    }

    @Test func anEnglishWordPushedOutWhileAnAddedOneIsTakenLeavesNoArrivalTime() throws {
        let key = ICloudSync.englishWordsKey, full = (0..<(EnglishWords.maxWords - 1)).map { "word\($0)x" }
        let w = ProbeWorld()
        let drive = w.drive("text-pushed")
        let a = ProbeMac("pushed-A", in: w, drive: drive), b = ProbeMac("pushed-B", in: w, drive: drive) { $0.englishWords = ["Quintor"] }
        SyncDriveText.rounds([b, a, b], from: 1, count: 1)
        a.edit(at: pt(5)) { $0.englishWords = full + ["Quintor"] }
        b.edit(at: pt(6)) { $0.englishWords = ["Vexmir"] }
        b.sync(at: pt(6.5))
        SyncDriveText.rounds([a, b, a], from: 7, count: 1)
        try #require([a, b].allSatisfy { $0.config.englishWords.count == EnglishWords.maxWords }, "setup: \(a.config.englishWords.count) words")
        let oldest = try #require(a.config.englishWords.first), id = EnglishWords.key(oldest)
        try #require(Self.arrivals(key, in: drive).contains(id), "setup: \(oldest) has an arrival time")
        a.edit(at: pt(20)) { config in
            config.addedEnglishWords.append("Brunox")
            config.englishWords[config.englishWords.count - 1] = config.englishWords[config.englishWords.count - 1].uppercased()
        }
        a.sync(at: pt(20.5))
        b.sync(at: pt(21))
        try #require(b.config.englishWords.contains("Brunox") && !b.config.englishWords.contains(oldest), "setup: \(oldest) was pushed out on B")
        for run in 0..<2 {
            let words = Set(b.config.englishWords.map(EnglishWords.key))
            let left = Self.arrivals(key, in: drive).filter { !words.contains($0) && ($0.count != 32 || $0.contains { !$0.isHexDigit }) }
            expectProbe(left.isEmpty, "after run \(run + 1): no arrival time of a word that isn't in the list (\(left.prefix(5)))")
            SyncDriveText.rounds([a, b], from: 22 + Double(run) * 2, count: 1)
        }
        expectProbe(Set(a.config.englishWords) == Set(b.config.englishWords), "both hold the same words")
    }
}

import AllInOneIMETestSupport
import Foundation
import Testing
@testable import AllInOneIMECore

struct EditableItem: Sendable, CustomTestStringConvertible {
    let list: SyncedListKey
    let name: String, another: String
    let set: @Sendable (inout Config, _ name: String, _ version: String) -> Void
    let read: @Sendable (Config, _ name: String) -> String?
    let theirs: String, saved: String

    var testDescription: String { list.key }

    static let command = EditableItem(
        list: .commands, name: "alpha", another: "gamma",
        set: { c, n, v in if let i = c.customCommands.firstIndex(where: { $0.name == n }) { c.customCommands[i].prompt = v } },
        read: { c, n in c.customCommands.first { $0.name == n }?.prompt }, theirs: "edited on the other Mac", saved: "saved in Settings during the run")
    static let hiddenWord = EditableItem(
        list: .hiddenWords, name: "Acme", another: "Cobalt",
        set: { c, n, v in if let i = c.redaction.customWords.firstIndex(where: { $0.lowercased() == n.lowercased() }) { c.redaction.customWords[i] = v } },
        read: { c, n in c.redaction.customWords.first { $0.lowercased() == n.lowercased() } }, theirs: "ACME", saved: "acme")
    static let englishWord = EditableItem(
        list: .englishWords, name: "Zorblax", another: "Vexmir",
        set: { c, n, v in if let i = c.englishWords.firstIndex(where: { EnglishWords.key($0) == EnglishWords.key(n) }) { c.englishWords[i] = v } },
        read: { c, n in c.englishWords.first { EnglishWords.key($0) == EnglishWords.key(n) } }, theirs: "ZORBLAX", saved: "zorBlax")

    static let all: [EditableItem] = [command, hiddenWord, englishWord]
}

@Suite(.serialized)
struct SyncListMergeRound2SaveAcceptanceTests {
    @Test(arguments: EditableItem.all)
    func anEditSavedInSettingsDuringTheRunWinsOverTheIncomingEditOfTheSameItem(_ item: EditableItem) throws {
        for waiterIsA in [true, false] {
            let p = SyncedPair(item.list, "saveSame-\(waiterIsA)")
            try #require(p.ready && item.read(p.a.config, item.name) != nil, "setup: \(p.report)")
            let (here, other) = p.roles(waiterIsA)
            other.edit(at: pt(10)) { item.set(&$0, item.name, item.theirs) }
            other.sync(at: pt(10))
            here.engine.runSavingDuringTheWrite(at: pt(11)) { item.set(&$0, item.name, item.saved) }
            let right = item.read(here.config, item.name)
            p.settle(other, here, from: 12)
            let who = "\(item.list.key), Settings on \(here.name)"
            expectProbe(right == item.saved, "\(who): the save stays in the file after the run (has \(right ?? "-"))")
            expectProbe(item.read(here.config, item.name) == item.saved && item.read(other.config, item.name) == item.saved,
                        "\(who): the save, the newest edit, on both Macs (\(item.read(here.config, item.name) ?? "-"), \(item.read(other.config, item.name) ?? "-"))")
        }
    }

    @Test(arguments: EditableItem.all)
    func withNoSaveDuringTheRunTheIncomingEditArrives(_ item: EditableItem) throws {
        let p = SyncedPair(item.list, "saveNone")
        try #require(p.ready, "setup: \(p.report)")
        p.a.edit(at: pt(10)) { item.set(&$0, item.name, item.theirs) }
        p.a.sync(at: pt(10))
        p.b.sync(at: pt(11))
        p.settle(from: 12)
        expectProbe(item.read(p.a.config, item.name) == item.theirs && item.read(p.b.config, item.name) == item.theirs, "\(item.list.key): \(p.report)")
    }

    @Test(arguments: EditableItem.all)
    func anEditOfAnotherItemSavedDuringTheRunAndTheIncomingEditBothHold(_ item: EditableItem) throws {
        let p = SyncedPair(item.list, "saveOther")
        try #require(p.ready, "setup: \(p.report)")
        let mine = item.list.key == ICloudSync.commandsKey ? "saved for another" : item.another.uppercased()
        p.a.edit(at: pt(10)) { item.set(&$0, item.name, item.theirs) }
        p.a.sync(at: pt(10))
        p.b.engine.runSavingDuringTheWrite(at: pt(11)) { item.set(&$0, item.another, mine) }
        p.settle(from: 12)
        for mac in [p.a, p.b] {
            expectProbe(item.read(mac.config, item.name) == item.theirs && item.read(mac.config, item.another) == mine,
                        "\(item.list.key) on \(mac.name): \(item.read(mac.config, item.name) ?? "-"), \(item.read(mac.config, item.another) ?? "-")")
        }
    }
}

struct JargonWaitingPair {
    let world = ProbeWorld()
    let drive: URL
    let a: ProbeMac, b: ProbeMac
    let jargon: Data
    var jargonURL: URL { drive.appendingPathComponent("\(ICloudSync.folderName)/\(ICloudSync.jargonFile)") }
    var placeholderURL: URL { drive.appendingPathComponent("\(ICloudSync.folderName)/\(ICloudSyncFolder.placeholderName(of: ICloudSync.jargonFile))") }

    init(_ name: String) throws {
        drive = world.drive(name)
        b = ProbeMac("\(name)-B", in: world, drive: drive) { $0.customCommands = ["alpha", "beta"].map(probeCommand) }
        b.jargon("a term from B\n", at: pt(0))
        b.sync(at: pt(1))
        b.edit(at: pt(2)) { $0.customCommands.append(probeCommand("gamma")) }
        b.sync(at: pt(2))
        jargon = try Data(contentsOf: drive.appendingPathComponent("\(ICloudSync.folderName)/\(ICloudSync.jargonFile)"))
        a = ProbeMac("\(name)-A", in: world, drive: drive)
        try FileManager.default.removeItem(at: jargonURL)
        try Data("bplist00 placeholder".utf8).write(to: placeholderURL)
        let report = a.sync(at: pt(3))
        try #require(report.waitingFor.contains(.jargon) && !a.state.joined.contains(.jargon), "setup: A's jargon didn't wait: \(report)")
        try #require(a.state.entries[ICloudSync.commandsKey] != nil && a.commands == ["alpha", "beta", "gamma"], "setup: A's commands \(a.commands)")
    }

    func arrive() throws {
        try FileManager.default.removeItem(at: placeholderURL)
        try jargon.write(to: jargonURL)
    }

    func settle(from minute: Double) {
        for i in 0..<3 {
            a.sync(at: pt(minute + Double(2 * i)))
            b.sync(at: pt(minute + Double(2 * i) + 1))
        }
    }

    var report: String { "A: \(a.commands), B: \(b.commands)" }
}

@Suite(.serialized)
struct SyncListMergeRound2JargonAcceptanceTests {
    @Test(arguments: [true, false], [true, false])
    func aCommandDeletedOnOneMacStaysDeletedWhileTheJargonListWaits(_ aDeletes: Bool, _ deletionIsNewer: Bool) throws {
        let p = try JargonWaitingPair("jw-\(aDeletes)-\(deletionIsNewer)")
        let (deleter, adder) = aDeletes ? (p.a, p.b) : (p.b, p.a)
        deleter.edit(at: pt(deletionIsNewer ? 11 : 10)) { c in c.customCommands.removeAll { $0.name == "beta" } }
        adder.edit(at: pt(deletionIsNewer ? 10 : 11)) { $0.customCommands.append(probeCommand("delta")) }
        p.b.sync(at: pt(12))
        let report = p.a.sync(at: pt(13))
        try #require(report.waitingFor.contains(.jargon), "setup: A's jargon list no longer waits")
        p.settle(from: 14)
        let who = "\(deleter.name) deletes, the deletion the \(deletionIsNewer ? "newer" : "older")"
        expectProbe(!p.a.commands.contains("beta") && !p.b.commands.contains("beta"), "\(who): beta stays deleted (\(p.report))")
        expectProbe(p.a.commands.contains("delta") && p.b.commands.contains("delta"), "\(who): delta kept on both (\(p.report))")
    }

    @Test func aDeletionAloneArrivesWhileTheJargonListWaitsAndAfter() throws {
        let p = try JargonWaitingPair("jw-alone")
        p.b.edit(at: pt(10)) { c in c.customCommands.removeAll { $0.name == "beta" } }
        p.b.sync(at: pt(10))
        p.a.sync(at: pt(11))
        expectProbe(p.a.commands == ["alpha", "gamma"], "A while waiting: \(p.report)")
        try p.arrive()
        p.settle(from: 12)
        expectProbe(p.a.state.joined.contains(.jargon) && p.a.jargonText.contains("a term from B"), "A's jargon joined: \(p.a.jargonText)")
        expectProbe(p.a.commands == ["alpha", "gamma"] && p.b.commands == ["alpha", "gamma"], "after: \(p.report)")
    }
}

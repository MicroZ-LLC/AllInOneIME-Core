import AllInOneIMETestSupport
import Foundation
import Testing
@testable import AllInOneIMECore

@Suite(.serialized)
struct Round6SyncWrapperDepthTests {
    let t0 = SyncRig.t0
    func t(_ minutes: Double) -> Date { t0.addingTimeInterval(minutes * 60) }

    static func nested(_ levels: Int) -> String {
        String(repeating: #"{"a":"#, count: levels) + "0" + String(repeating: "}", count: levels)
    }

    static func futureCommand(_ levels: Int) throws -> AIConfig.JSONValue {
        let text = #"{"type":"future-kind","name":"later","deep":"# + nested(levels) + "}"
        return try OutsideJSON.decode(AIConfig.JSONValue.self, from: Data(text.utf8))
    }

    static func commandAtTheLimit() throws -> AIConfig.JSONValue { try futureCommand(OutsideJSON.maximumDepth - 3) }

    var remoteFile: String { ICloudSync.settingsFile }

    static func files(_ rig: SyncRig) -> [String] {
        ((try? FileManager.default.contentsOfDirectory(atPath: rig.folder.url.path)) ?? []).sorted()
    }

    static func data(_ url: URL) -> Data { (try? Data(contentsOf: url)) ?? Data() }

    enum ConfigDepth: Int, CaseIterable, Sendable, CustomTestStringConvertible {
        case atTheLimit = 0
        case oneLess = 1

        var depth: Int { OutsideJSON.maximumDepth - rawValue }
        var testDescription: String { "config.json \(depth) deep" }
    }

    func mac(_ rig: SyncRig, _ depth: ConfigDepth = .atTheLimit) throws -> SyncMac {
        let command = try Self.futureCommand(depth.depth - 3)
        let a = try rig.mac("A") { $0.unreadCustomCommands = [command] }
        let file = Self.data(a.configURL)
        #expect(OutsideJSON.isShallow(file, limit: depth.depth), "the control: config.json is \(depth.depth) deep")
        #expect(!OutsideJSON.isShallow(file, limit: depth.depth - 1), "the control: config.json is \(depth.depth) deep")
        #expect(try a.config().unreadCustomCommandNames == ["later"], "the control: the config loads with the command")
        return a
    }

    @Test(arguments: ConfigDepth.allCases)
    func aDeepCommandSyncsTwiceOnOneMac(_ depth: ConfigDepth) throws {
        let rig = try SyncRig()
        let a = try mac(rig, depth)
        let first = a.sync(at: t(0))
        #expect(first.outcome == .synced && first.setAside == nil)
        let remote = Self.data(rig.folder.url.appendingPathComponent(remoteFile))
        #expect(String(decoding: remote, as: UTF8.self).contains(#""later""#), "the command wasn't uploaded")
        let record = a.state
        #expect(record.entries[ICloudSync.commandsKey] != nil, "the record lost the command's entry")
        #expect(record.hasSynced)

        try a.edit(at: t(1)) { $0.typeOut = true }
        let second = a.sync(at: t(2))
        #expect(second.setAside == nil, "settings.json that this Mac wrote was set aside as unreadable: \(Self.files(rig))")
        #expect(second.outcome == .synced, "\(second.outcome)")
        #expect(Self.files(rig).allSatisfy { !$0.contains("unreadable") }, "\(Self.files(rig))")
        #expect(!second.joining.contains(.jargon), "this Mac joined again: its record was read as none")
        let after = a.state
        #expect(after.macID == record.macID, "this Mac's record was reset: a new Mac id")
        #expect(after.entries[ICloudSync.commandsKey] == record.entries[ICloudSync.commandsKey], "the record lost the command's entry")
        #expect(try rig.settingsJSON()["typeOut"] != nil, "the change made after the first sync wasn't uploaded")
        #expect(try a.config().unreadCustomCommandNames == ["later"], "this Mac's config lost the command")

        let third = a.sync(at: t(3))
        #expect(third.setAside == nil && a.state.macID == record.macID, "the third run: \(Self.files(rig))")
    }

    @Test(arguments: ConfigDepth.allCases)
    func aDeepCommandReachesAnotherMac(_ depth: ConfigDepth) throws {
        let rig = try SyncRig()
        let a = try mac(rig, depth)
        #expect(a.sync(at: t(0)).outcome == .synced)
        let b = try rig.mac("B")
        let report = b.sync(at: t(1))
        #expect(report.setAside == nil, "Mac B set aside the settings.json Mac A wrote: \(Self.files(rig))")
        #expect(report.outcome == .synced, "\(report.outcome)")
        let config = try b.config()
        #expect(config.unreadCustomCommandNames == ["later"], "the command didn't reach Mac B: \(config.unreadCustomCommandNames)")
        #expect(OutsideJSON.isShallow(Self.data(b.configURL)), "Mac B's config.json is past the limit")
        let macID = b.state.macID
        #expect(b.sync(at: t(2)).setAside == nil && b.state.macID == macID, "Mac B's next run: \(Self.files(rig))")
        #expect(a.sync(at: t(3)).setAside == nil, "Mac A set aside the file after Mac B's run: \(Self.files(rig))")
    }

    @Test func theRecordWithTheCommandReadsBack() throws {
        let rig = try SyncRig()
        let url = rig.root.appendingPathComponent("state.json")
        var state = ICloudSync.State(macID: "mac-1")
        state.entries[ICloudSync.commandsKey] = ICloudSync.Entry(value: .array([try Self.commandAtTheLimit()]),
                                                                 stamp: ICloudSync.Stamp(modified: t0, by: "mac-1"))
        state.joined = [.jargon]
        try state.write(to: url)
        let read = ICloudSync.State.load(from: url)
        #expect(read.macID == "mac-1", "state.json written with the command was read as none")
        #expect(read.entries == state.entries && read.joined == [.jargon])
    }

    @Test func theRemoteFileWithTheCommandParses() throws {
        let entry = ICloudSync.Entry(value: .array([try Self.commandAtTheLimit()]), stamp: ICloudSync.Stamp(modified: t0, by: "mac-1"))
        let data = ICloudSync.RemoteSettings().patched(with: [ICloudSync.commandsKey: entry])
        let parsed = try? ICloudSync.RemoteSettings.parse(data)
        #expect(parsed != nil, "settings.json written with the command is refused as not an object")
        #expect(parsed?.entries[ICloudSync.commandsKey] == entry)
    }

    @Test func twoLevelsLessSyncsTwice() throws {
        let rig = try SyncRig()
        let command = try Self.futureCommand(OutsideJSON.maximumDepth - 5)
        let a = try rig.mac("A") { $0.unreadCustomCommands = [command] }
        #expect(a.sync(at: t(0)).setAside == nil)
        let macID = a.state.macID
        #expect(a.state.entries[ICloudSync.commandsKey] != nil)
        #expect(a.sync(at: t(1)).setAside == nil && a.state.macID == macID)
    }

    @Test func aCommandTooDeepForTheConfigNeverReachesIt() throws {
        let rig = try SyncRig()
        let a = try rig.mac("A") { $0.typeOut = true }
        #expect(a.sync(at: t(0)).outcome == .synced)
        let tooDeep = try Self.futureCommand(OutsideJSON.maximumDepth - 2)
        let entry = ICloudSync.Entry(value: .array([tooDeep]), stamp: ICloudSync.Stamp(modified: t(1), by: "another-mac"))
        let url = rig.folder.url.appendingPathComponent(remoteFile)
        let remote = try ICloudSync.RemoteSettings.parse(Self.data(url))
        try remote.patched(with: [ICloudSync.commandsKey: entry]).write(to: url)
        _ = a.sync(at: t(2))
        let config = try a.config()
        #expect(config.typeOut && config.unreadCustomCommandNames.isEmpty)
        #expect(OutsideJSON.isShallow(Self.data(a.configURL)))
        _ = a.sync(at: t(3))
        #expect(throws: Never.self) { try a.config() }
    }
}

import Foundation
import Testing
@testable import AllInOneIMECore

@Suite(.serialized)
struct ICloudSyncPresetRestoreTests {
    let t0 = SyncRig.t0
    func t(_ minutes: Double) -> Date { t0.addingTimeInterval(minutes * 60) }

    @Test func aDeletedPresetAddedBackComesBackOnTheOtherMac() throws {
        let rig = try SyncRig()
        let a = try rig.mac("A"), b = try rig.mac("B")
        a.sync(at: t(0))
        b.sync(at: t(1))
        try a.edit(at: t(2)) { $0.presetCommands["translate"] = PresetOverride(deleted: true) }
        a.sync(at: t(3))
        b.sync(at: t(4))
        #expect(try b.config().presetCommands["translate"]?.deleted == true)
        try a.edit(at: t(5)) { $0.presetCommands["translate"] = nil }
        #expect(a.sync(at: t(6)).uploaded == ["presetCommands"])
        let report = b.sync(at: t(7))
        #expect(report.refused.isEmpty && report.applied == ["presetCommands"])
        #expect(try b.config().presetCommands.isEmpty)
    }

    @Test func theOnlyPresetEditedRestoredToItsDefaultOnTheOtherMacToo() throws {
        let rig = try SyncRig()
        let a = try rig.mac("A") { $0.presetCommands["improve"] = PresetOverride(prompt: "Shorter.") }
        let b = try rig.mac("B")
        a.sync(at: t(0))
        b.sync(at: t(1))
        #expect(try b.config().presetCommands["improve"]?.prompt == "Shorter.")
        try a.edit(at: t(2)) { $0.presetCommands["improve"] = nil }
        a.sync(at: t(3))
        let report = b.sync(at: t(4))
        #expect(report.refused.isEmpty)
        #expect(try b.config().presetCommands.isEmpty)
    }

    @Test func aLaterVersionsPresetOutlivesTheOnlyPresetEditedRestored() throws {
        let rig = try SyncRig()
        let a = try rig.mac("A") { $0.presetCommands["improve"] = PresetOverride(prompt: "Shorter.") }
        let b = try rig.mac("B")
        a.sync(at: t(0))
        b.sync(at: t(1))
        a.sync(at: t(2))
        let later: [String: Any] = ["improve": ["prompt": "Shorter."], "futurePreset": ["prompt": "later"]]
        try put(rig, ["presetCommands": later], at: t(5), by: "NEWER")
        b.sync(at: t(6))
        try a.edit(at: t(7)) { $0.presetCommands["improve"] = nil }
        #expect(a.sync(at: t(8)).uploaded == ["presetCommands"])
        let future: AIConfig.JSONValue = .object(["prompt": .string("later")])
        #expect(try entry(rig, "presetCommands")?.value == .object(["futurePreset": future]))
        let report = b.sync(at: t(9))
        #expect(report.refused.isEmpty && report.applied == ["presetCommands"])
        let presets = try #require(try object(b.configURL)["presetCommands"] as? [String: [String: Any]])
        #expect(presets.keys.sorted() == ["futurePreset"] && presets["futurePreset"]?["prompt"] as? String == "later")
        #expect(a.sync(at: t(10)).uploaded.isEmpty)
    }

    @Test func aLaterVersionsRemovalOfEveryPresetTakesItsPresetsAlong() throws {
        let rig = try SyncRig()
        let a = try rig.mac("A") { $0.presetCommands["improve"] = PresetOverride(prompt: "Shorter.") }
        let b = try rig.mac("B")
        a.sync(at: t(0))
        b.sync(at: t(1))
        let later: [String: Any] = ["improve": ["prompt": "Shorter."], "futurePreset": ["prompt": "later"]]
        try put(rig, ["presetCommands": later], at: t(5), by: "NEWER")
        b.sync(at: t(6))
        #expect(try b.config().presetCommands["futurePreset"]?.prompt == "later")
        try put(rig, ["presetCommands": NSNull()], at: t(7), by: "NEWER")
        let report = b.sync(at: t(8))
        #expect(report.refused.isEmpty && report.applied == ["presetCommands"])
        #expect(try object(b.configURL)["presetCommands"] == nil)
        #expect(b.sync(at: t(9)).uploaded.isEmpty)
        #expect(try entry(rig, "presetCommands").map { $0.value == nil } == true)
    }

    private func object(_ url: URL) throws -> [String: Any] {
        try #require(try JSONSerialization.jsonObject(with: Data(contentsOf: url)) as? [String: Any])
    }

    private func entry(_ rig: SyncRig, _ key: String) throws -> ICloudSync.Entry? {
        let data = try Data(contentsOf: rig.folder.url.appendingPathComponent(ICloudSync.settingsFile))
        return try ICloudSync.RemoteSettings.parse(data).entries[key]
    }

    private func put(_ rig: SyncRig, _ entries: [String: Any], at date: Date, by: String) throws {
        let url = rig.folder.url.appendingPathComponent(ICloudSync.settingsFile)
        var file = try #require(try JSONSerialization.jsonObject(with: Data(contentsOf: url)) as? [String: Any])
        for (key, value) in entries {
            let stamp: [String: Any] = ["modified": ICloudSync.dateText(date), "by": by]
            file[key] = stamp.merging(value is NSNull ? ["deleted": true] : ["value": value]) { old, _ in old }
        }
        try JSONSerialization.data(withJSONObject: file).write(to: url)
    }
}

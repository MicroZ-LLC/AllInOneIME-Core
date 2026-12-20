import Foundation
import Testing
@testable import AllInOneIMECore

@Suite(.serialized)
struct ICloudSyncCommandTriggerTests {
    let t0 = SyncRig.t0
    func t(_ minutes: Double) -> Date { t0.addingTimeInterval(minutes * 60) }

    @Test func theTriggerComesToTheOtherMacsAndBackToAt() throws {
        let rig = try SyncRig()
        let a = try rig.mac("A"), b = try rig.mac("B")
        a.sync(at: t(0))
        b.sync(at: t(1))
        try a.edit(at: t(2)) { $0.commandTrigger = "~" }
        #expect(a.sync(at: t(3)).uploaded == ["commandTrigger"])
        #expect(b.sync(at: t(4)).applied == ["commandTrigger"])
        #expect(try b.config().commandTrigger == "~")
        let entry = try #require(try rig.settingsJSON()["commandTrigger"] as? [String: Any])
        #expect(entry["value"] as? String == "~")
        try b.edit(at: t(5)) { $0.commandTrigger = "@" }
        #expect(b.sync(at: t(6)).uploaded == ["commandTrigger"])
        #expect(a.sync(at: t(7)).applied == ["commandTrigger"])
        #expect(try a.config().commandTrigger == "@")
        #expect(!(try String(contentsOf: a.configURL, encoding: .utf8)).contains("commandTrigger"))
        #expect(a.sync(at: t(8)).applied.isEmpty && b.sync(at: t(9)).uploaded.isEmpty)
    }

    @Test func aTriggerSettingsRefusesIsRefusedFromICloud() throws {
        let env = ICloudSync.Environment()
        for trigger in Config.commandTriggers + ["|"] {
            #expect(ICloudSync.problem("commandTrigger", .string(trigger), environment: env) == nil, "\(trigger)")
        }
        for refused in ["-", ",", "'", "a", "7", " ", "~~", ""] {
            #expect(ICloudSync.problem("commandTrigger", .string(refused), environment: env) == .outOfRange, "\(refused)")
        }
        #expect(ICloudSync.problem("commandTrigger", .number(1), environment: env) == .wrongType)
        #expect(ICloudSync.problem("commandTrigger", nil, environment: env) == .cannotDelete)

        var config = Config.default
        config.commandTrigger = "~"
        let applied = ICloudSync.applying(["commandTrigger": .string("-")], to: config, environment: env)
        #expect(applied.config.commandTrigger == "~" && applied.applied.isEmpty && applied.rejected == ["commandTrigger": .outOfRange])
        let taken = ICloudSync.applying(["commandTrigger": .string("#")], to: config, environment: env)
        #expect(taken.config.commandTrigger == "#" && taken.applied == ["commandTrigger"])
    }

    @Test func anAppsAutocompleteIsEachMacsOwn() throws {
        let rig = try SyncRig()
        let a = try rig.mac("A"), b = try rig.mac("B")
        a.sync(at: t(0))
        b.sync(at: t(1))
        try b.edit(at: t(2)) { $0.appProfiles["com.apple.mail"] = AppProfile(autocomplete: false) }
        #expect(b.sync(at: t(3)).uploaded.isEmpty, "only autocomplete: nothing to sync")
        try a.edit(at: t(4)) { $0.appProfiles["com.apple.mail"] = AppProfile(noAI: true, autocomplete: true) }
        #expect(a.sync(at: t(5)).uploaded == ["appProfiles.com.apple.mail"])
        let entry = try #require(try rig.settingsJSON()["appProfiles.com.apple.mail"] as? [String: Any])
        #expect(entry["value"] as? [String: Bool] == ["noAI": true], "\(entry)")
        #expect(b.sync(at: t(6)).applied == ["appProfiles.com.apple.mail"])
        #expect(try b.config().profile(for: "com.apple.mail") == AppProfile(noAI: true, autocomplete: false))
        #expect(try a.config().profile(for: "com.apple.mail") == AppProfile(noAI: true, autocomplete: true))
        try a.edit(at: t(7)) { $0.appProfiles["com.apple.mail"] = nil }
        a.sync(at: t(8))
        b.sync(at: t(9))
        #expect(try b.config().profile(for: "com.apple.mail") == AppProfile(autocomplete: false))
        #expect(a.sync(at: t(10)).applied.isEmpty && b.sync(at: t(11)).uploaded.isEmpty)
    }

    @Test func anAppsSuggestionsAreEachMacsOwn() throws {
        let rig = try SyncRig()
        let a = try rig.mac("A"), b = try rig.mac("B")
        let slack = "com.tinyspeck.slackmacgap"
        a.sync(at: t(0))
        b.sync(at: t(1))
        try a.edit(at: t(2)) { $0.appProfiles[slack] = AppProfile(noAI: true) }
        #expect(a.sync(at: t(3)).uploaded == ["appProfiles.\(slack)"])
        #expect(b.sync(at: t(4)).applied == ["appProfiles.\(slack)"])
        func iCloudsSlack() throws -> [String: Any]? {
            try #require(try rig.settingsJSON()["appProfiles.\(slack)"] as? [String: Any])["value"] as? [String: Any]
        }
        try a.edit(at: t(5)) { $0.changeProfile(for: slack) { $0.suggestions = false } }
        #expect(a.sync(at: t(6)).uploaded.isEmpty, "only suggestions: nothing to sync")
        #expect(try iCloudsSlack()?["suggestions"] == nil)
        #expect(b.sync(at: t(7)).applied.isEmpty)
        #expect(try b.config().profile(for: slack) == AppProfile(noAI: true))
        #expect(try a.config().profile(for: slack) == AppProfile(noAI: true, suggestions: false))
        try a.edit(at: t(8)) { $0.changeProfile(for: slack) { $0.suggestions = nil } }
        try b.edit(at: t(9)) { $0.changeProfile(for: slack) { $0.typeOut = true } }
        #expect(b.sync(at: t(10)).uploaded == ["appProfiles.\(slack)"])
        a.sync(at: t(11))
        #expect(try a.config().profile(for: slack) == AppProfile(typeOut: true, noAI: true))
        #expect(try b.config().profile(for: slack) == AppProfile(typeOut: true, noAI: true))
        #expect(try iCloudsSlack()?["suggestions"] == nil)
        try a.edit(at: t(12)) { $0.changeProfile(for: slack) { $0.suggestions = false } }
        try a.edit(at: t(13)) { $0.changeProfile(for: slack) { $0.typeOut = false } }
        #expect(a.sync(at: t(14)).uploaded == ["appProfiles.\(slack)"])
        #expect(try iCloudsSlack()?["suggestions"] == nil)
        b.sync(at: t(15))
        #expect(try b.config().profile(for: slack) == AppProfile(typeOut: false, noAI: true))
        #expect(try a.config().profile(for: slack) == AppProfile(typeOut: false, noAI: true, suggestions: false))
        var stale = try rig.settingsJSON()
        var entry = try #require(stale["appProfiles.\(slack)"] as? [String: Any])
        entry["value"] = ["noAI": true, "typeOut": false, "suggestions": false]
        stale["appProfiles.\(slack)"] = entry
        try JSONSerialization.data(withJSONObject: stale).write(to: rig.folder.url.appendingPathComponent(ICloudSync.settingsFile))
        try b.edit(at: t(16)) { $0.changeProfile(for: slack) { $0.typeOut = nil } }
        b.sync(at: t(17))
        #expect(try b.config().profile(for: slack) == AppProfile(noAI: true))
        #expect(try iCloudsSlack()?["suggestions"] == nil)
        #expect(a.sync(at: t(18)).applied == ["appProfiles.\(slack)"])
        #expect(try a.config().profile(for: slack) == AppProfile(noAI: true, suggestions: false))
        #expect(a.sync(at: t(19)).uploaded.isEmpty && b.sync(at: t(20)).uploaded.isEmpty)
    }

    @Test func everyAppFieldIsKnown() throws {
        let every = AppProfile(inputLanguage: .english, rewriteStyles: [], typeOut: true, noAI: true, translateAlways: true,
                               autocomplete: true, suggestions: false, suggestionsInsert: .title)
        let data = try JSONEncoder().encode(every)
        let fields = try #require(try JSONSerialization.jsonObject(with: data) as? [String: Any])
        #expect(Set(fields.keys) == ICloudSync.knownFields(of: ICloudSync.appPrefix + "com.apple.mail"))
        #expect(ICloudSync.thisMacsOwnAppFields.isSubset(of: Set(fields.keys)))
    }

    @Test func everyConfigKeyIsSyncedOrNeverSynced() {
        let carried: Set = ["appProfiles"]
        for key in Config.allKeys {
            #expect(ICloudSync.category(of: key) != nil || ICloudSync.neverSynced.contains(key) || carried.contains(key),
                    "\(key): neither synced nor in ICloud.neverSynced")
        }
        let synced = ICloudSync.values(of: .default, in: Set(ICloudSync.Category.allCases))
        #expect(synced["commandTrigger"] == .string("@"))
    }
}

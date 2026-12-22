import AllInOneIMETestSupport
import CryptoKit
import Foundation
import Testing
@testable import AllInOneIMECore

private let start = Date(timeIntervalSince1970: 1_800_000_000)
private let hour: TimeInterval = 3600
private let day: TimeInterval = 24 * 3600

private func later(_ seconds: TimeInterval) -> Date { start.addingTimeInterval(seconds) }

private func numbers(_ count: Int) -> [String] {
    (0..<count).map { index in
        let hex = String(UInt64(index + 1) &* 0x9E37_79B9_7F4A_7C15, radix: 16)
        return String(repeating: "0", count: 16 - hex.count) + hex
    }
}

private func chosen(_ share: Int?, _ version: String, from all: [String]) -> Set<String> {
    Set(all.filter { UpdateShare.includes(share, version: version, number: $0) })
}

private struct FrozenManifestOf074And078: Decodable {
    var schema: Int
    var generated: String?
    var version: String
    var build: String
    var minimumSystemVersion: String
    var url: String
    var sha256: String
    var size: Int64
    var notesURL: String?
    var summary: [String: String]?

    static func parse(_ data: Data) throws -> FrozenManifestOf074And078 {
        struct Schema: Decodable { var schema: Int }
        let schema = try JSONDecoder().decode(Schema.self, from: data).schema
        try #require(schema == 1)
        return try JSONDecoder().decode(FrozenManifestOf074And078.self, from: data)
    }
}

struct AutomaticUpdateAcceptanceTests {
    @Test func theManifestShareIsReadAsGiven() throws {
        let server = TestUpdateServer()
        #expect(try server.decoded(server.manifest()).share == nil)
        var fields = server.manifest()
        fields["share"] = NSNull()
        #expect(try server.decoded(fields).share == 0)
        for share in [1, 25, 100] {
            fields["share"] = share
            #expect(try server.decoded(fields).share == share)
        }
        fields["share"] = 0
        #expect(try server.decoded(fields).share == 0)
    }

    @Test func aMalformedShareReadsAsZeroAndKeepsTheManifest() throws {
        let server = TestUpdateServer()
        let values: [Any] = [NSNull(), "25", "", 12.5, true, [String: Int](), ["percent": 25], [25]]
        for value in values {
            var fields = server.manifest()
            fields["share"] = value
            let manifest = try server.decoded(fields)
            #expect(manifest.share == 0, "share \(value)")
            #expect(manifest.version == "0.7.0" && manifest.size == 1000)
        }
        var broken = server.manifest()
        broken["share"] = "25"
        broken["version"] = nil
        #expect(throws: (any Error).self) { try server.decoded(broken) }
    }

    @Test func oldParsersOf074And078AcceptAManifestWithAShare() throws {
        let server = TestUpdateServer()
        var fields = server.manifest()
        fields["share"] = 25
        let data = try JSONSerialization.data(withJSONObject: fields)
        let manifest = try FrozenManifestOf074And078.parse(data)
        #expect(manifest.version == "0.7.0" && manifest.build == "9" && manifest.size == 1000)
    }

    @Test func aSignedManifestWithAShareVerifies() throws {
        let server = TestUpdateServer()
        var fields = server.manifest()
        fields["share"] = 25
        let data = try JSONSerialization.data(withJSONObject: fields)
        let signature = Data(try server.key.signature(for: data).base64EncodedString().utf8)
        let manifest = try Updater.verify(manifest: data, signature: signature, publicKey: server.key.publicKey.rawRepresentation)
        #expect(manifest.share == 25 && manifest.version == "0.7.0")
    }

    @Test func noShareOrAFullShareIsEverybodyAndZeroIsNobody() {
        let all = numbers(2000)
        for share in [nil, 100] {
            #expect(chosen(share, "0.8.0", from: all).count == all.count, "share \(String(describing: share))")
        }
        for share in [0, -1, -100] {
            #expect(chosen(share, "0.8.0", from: all).isEmpty, "share \(share)")
        }
    }

    @Test func aShareOutsideOneToAHundredIncludesNoInstallation() {
        let all = numbers(2000)
        for share in [101, 1000, -5, 0] {
            #expect(chosen(share, "0.8.0", from: all).isEmpty, "share \(share)")
        }
        for share in [nil, 100] {
            #expect(chosen(share, "0.8.0", from: all).count == all.count, "share \(String(describing: share))")
        }
    }

    @Test func aShareIsRoughlyThatManyMacsAndStable() {
        let all = numbers(2000)
        let one = chosen(1, "0.8.0", from: all)
        #expect((1...60).contains(one.count), "1 percent chose \(one.count)")
        let quarter = chosen(25, "0.8.0", from: all)
        #expect((400...600).contains(quarter.count), "25 percent chose \(quarter.count)")
        let half = chosen(50, "0.8.0", from: all)
        #expect((880...1120).contains(half.count), "50 percent chose \(half.count)")
        #expect(chosen(25, "0.8.0", from: all) == quarter)
    }

    @Test func raisingTheShareNeverDropsAMac() {
        let all = numbers(2000)
        var before = Set<String>()
        for share in 0...100 {
            let now = chosen(share, "0.8.0", from: all)
            #expect(before.isSubset(of: now), "share \(share) dropped a Mac")
            before = now
        }
        #expect(before.count == all.count)
    }

    @Test func anotherVersionPicksOtherMacs() {
        let all = numbers(2000)
        let first = chosen(25, "0.8.0", from: all)
        let second = chosen(25, "0.8.1", from: all)
        #expect(!first.isEmpty && !second.isEmpty)
        #expect(first != second)
        #expect(first.intersection(second).count < 250)
    }

    @Test func quietStartsTenMinutesAfterTheLastKey() {
        let quiet = UpdateQuiet(lastKey: 1000)
        #expect(!quiet.isQuiet(now: 1000))
        #expect(!quiet.isQuiet(now: 1599))
        #expect(quiet.isQuiet(now: 1600))
        #expect(quiet.isQuiet(now: 100_000))
        #expect(!quiet.isQuiet(now: 999))
        #expect(!quiet.isQuiet(now: 0))
    }

    @Test func eachOfTheEightFlagsAloneIsNotQuiet() {
        let flags: [(String, WritableKeyPath<UpdateQuiet, Bool>)] = [
            ("composing", \.composing), ("draft", \.draft), ("panelOpen", \.panelOpen), ("answering", \.answering),
            ("agentRunning", \.agentRunning), ("recording", \.recording), ("settingsOpen", \.settingsOpen),
            ("transferring", \.transferring)
        ]
        #expect(UpdateQuiet(lastKey: 1000).isQuiet(now: 1600))
        for (name, flag) in flags {
            var quiet = UpdateQuiet(lastKey: 1000)
            quiet[keyPath: flag] = true
            #expect(!quiet.isQuiet(now: 1600), "\(name)")
            #expect(!quiet.isQuiet(now: 100_000), "\(name)")
        }
    }

    @Test func attemptsAllowAfterADayAndFewerThanThreeFailures() {
        #expect(UpdateAttempts.allows("0.8.0", after: nil, now: start))
        for failures in 0...2 {
            let attempts = UpdateAttempts(version: "0.8.0", failures: failures, last: start)
            #expect(!UpdateAttempts.allows("0.8.0", after: attempts, now: start))
            #expect(!UpdateAttempts.allows("0.8.0", after: attempts, now: later(day - 1)))
            #expect(UpdateAttempts.allows("0.8.0", after: attempts, now: later(day)))
            #expect(UpdateAttempts.allows("0.8.0", after: attempts, now: later(-1)))
            #expect(UpdateAttempts.allows("0.8.1", after: attempts, now: start))
        }
        for failures in [3, 4] {
            let attempts = UpdateAttempts(version: "0.8.0", failures: failures, last: start)
            #expect(!UpdateAttempts.allows("0.8.0", after: attempts, now: later(100 * day)))
            #expect(!UpdateAttempts.allows("0.8.0", after: attempts, now: later(-day)))
            #expect(UpdateAttempts.allows("0.8.1", after: attempts, now: start))
        }
    }

    @Test func attemptsAreExhaustedAtThreeFailuresOfThatVersion() {
        #expect(!UpdateAttempts.isExhausted("0.8.0", after: nil))
        #expect(!UpdateAttempts.isExhausted("0.8.0", after: UpdateAttempts(version: "0.8.0", failures: 2, last: start)))
        #expect(UpdateAttempts.isExhausted("0.8.0", after: UpdateAttempts(version: "0.8.0", failures: 3, last: start)))
        #expect(UpdateAttempts.isExhausted("0.8.0", after: UpdateAttempts(version: "0.8.0", failures: 4, last: start)))
        #expect(!UpdateAttempts.isExhausted("0.8.1", after: UpdateAttempts(version: "0.8.0", failures: 3, last: start)))
    }

    @Test func addingAnAttemptCountsOnlyWhenAskedAndRestartsForAnotherVersion() {
        let first = UpdateAttempts.adding("0.8.0", to: nil, counts: true, now: start)
        #expect(first == UpdateAttempts(version: "0.8.0", failures: 1, last: start))
        let second = UpdateAttempts.adding("0.8.0", to: first, counts: true, now: later(day))
        #expect(second == UpdateAttempts(version: "0.8.0", failures: 2, last: later(day)))
        let uncounted = UpdateAttempts.adding("0.8.0", to: second, counts: false, now: later(2 * day))
        #expect(uncounted == UpdateAttempts(version: "0.8.0", failures: 2, last: later(2 * day)))
        let other = UpdateAttempts.adding("0.8.1", to: second, counts: true, now: later(hour))
        #expect(other == UpdateAttempts(version: "0.8.1", failures: 1, last: later(hour)))
        let otherUncounted = UpdateAttempts.adding("0.8.1", to: second, counts: false, now: later(hour))
        #expect(otherUncounted == UpdateAttempts(version: "0.8.1", failures: 0, last: later(hour)))
        #expect(UpdateAttempts.adding("0.8.0", to: nil, counts: false, now: start).failures == 0)
    }

    @Test func aReminderIsDueAfterThreeDaysThenEverySeven() {
        #expect(UpdateReminder.isDue("0.8.0", after: nil, now: start))
        for (times, days) in [(1, 3.0), (2, 7.0), (5, 7.0)] {
            let reminder = UpdateReminder(version: "0.8.0", times: times, last: start)
            #expect(!UpdateReminder.isDue("0.8.0", after: reminder, now: start), "times \(times)")
            #expect(!UpdateReminder.isDue("0.8.0", after: reminder, now: later(days * day - 1)), "times \(times)")
            #expect(UpdateReminder.isDue("0.8.0", after: reminder, now: later(days * day)), "times \(times)")
            #expect(UpdateReminder.isDue("0.8.0", after: reminder, now: later(-1)), "times \(times)")
            #expect(UpdateReminder.isDue("0.8.1", after: reminder, now: start), "times \(times)")
        }
    }

    @Test func addingAReminderCountsTheSameVersion() {
        let first = UpdateReminder.adding("0.8.0", to: nil, now: start)
        #expect(first == UpdateReminder(version: "0.8.0", times: 1, last: start))
        let second = UpdateReminder.adding("0.8.0", to: first, now: later(3 * day))
        #expect(second == UpdateReminder(version: "0.8.0", times: 2, last: later(3 * day)))
        let other = UpdateReminder.adding("0.8.1", to: second, now: later(4 * day))
        #expect(other == UpdateReminder(version: "0.8.1", times: 1, last: later(4 * day)))
    }

    private var ready: AutomaticUpdate {
        AutomaticUpdate(version: "0.8.0", share: nil, number: "0123456789abcdef", enabled: true, inPlace: true,
                        told: later(-day), attempts: nil)
    }

    private func changed(_ change: (inout AutomaticUpdate) -> Void) -> AutomaticUpdate {
        var update = ready
        change(&update)
        return update
    }

    private func exhausted(_ version: String) -> UpdateAttempts {
        UpdateAttempts(version: version, failures: 3, last: later(-30 * day))
    }

    @Test func installingWaitsADayAfterTelling() {
        #expect(ready.mayInstall(now: start))
        #expect(!changed { $0.told = nil }.mayInstall(now: start))
        #expect(!changed { $0.told = later(-day + 1) }.mayInstall(now: start))
        #expect(!changed { $0.told = start }.mayInstall(now: start))
        #expect(!changed { $0.told = later(1) }.mayInstall(now: start))
        #expect(!changed { $0.told = later(2 * day) }.mayInstall(now: start))
    }

    @Test func installingNeedsTheSwitchThePlaceAndTheShare() {
        #expect(changed { $0.share = 100 }.mayInstall(now: start))
        #expect(!changed { $0.enabled = false }.mayInstall(now: start))
        #expect(!changed { $0.inPlace = false }.mayInstall(now: start))
        #expect(!changed { $0.share = 0 }.mayInstall(now: start))
    }

    @Test func installingFollowsTheAttempts() {
        let recent = UpdateAttempts(version: "0.8.0", failures: 1, last: later(-day + 1))
        let old = UpdateAttempts(version: "0.8.0", failures: 2, last: later(-day))
        let other = UpdateAttempts(version: "0.7.9", failures: 3, last: start)
        #expect(!changed { $0.attempts = recent }.mayInstall(now: start))
        #expect(changed { $0.attempts = old }.mayInstall(now: start))
        #expect(changed { $0.attempts = other }.mayInstall(now: start))
        #expect(!changed { $0.attempts = exhausted("0.8.0") }.mayInstall(now: start))
    }

    @Test func remindingIsForMacsThatWillNotInstallByThemselves() {
        #expect(!ready.reminds)
        #expect(!changed { $0.inPlace = false }.reminds)
        #expect(changed { $0.enabled = false }.reminds)
        #expect(changed { $0.attempts = exhausted("0.8.0") }.reminds)
        #expect(!changed { $0.attempts = exhausted("0.7.9") }.reminds)
        #expect(!changed { $0.attempts = UpdateAttempts(version: "0.8.0", failures: 2, last: start) }.reminds)
        #expect(!changed { $0.enabled = false; $0.share = 0 }.reminds)
        #expect(!changed { $0.attempts = exhausted("0.8.0"); $0.share = 0 }.reminds)
    }

    @Test func installingAndRemindingUseTheShareOfThisVersionAndMac() throws {
        let all = numbers(2000)
        let inside = try #require(all.first { UpdateShare.includes(25, version: "0.8.0", number: $0) })
        let outside = try #require(all.first { !UpdateShare.includes(25, version: "0.8.0", number: $0) })
        #expect(changed { $0.share = 25; $0.number = inside }.mayInstall(now: start))
        #expect(!changed { $0.share = 25; $0.number = outside }.mayInstall(now: start))
        #expect(changed { $0.share = 25; $0.number = inside; $0.enabled = false }.reminds)
        #expect(!changed { $0.share = 25; $0.number = outside; $0.enabled = false }.reminds)
    }

    @Test func installingUpdatesIsOnUnlessTurnedOff() throws {
        #expect(Config.default.installsUpdates && Config.fresh.installsUpdates)
        #expect(try JSONDecoder().decode(Config.self, from: Data("{}".utf8)).installsUpdates)
        let older = #"{"checkForUpdates": true, "notifiesUpdates": false, "provider": "anthropic"}"#
        let before = try JSONDecoder().decode(Config.self, from: Data(older.utf8))
        #expect(before.installsUpdates)
        let written = try JSONSerialization.jsonObject(with: JSONEncoder().encode(before)) as? [String: Any]
        #expect(try #require(written)["installsUpdates"] == nil)
        var config = Config.default
        config.installsUpdates = false
        let data = try JSONEncoder().encode(config)
        let saved = try JSONDecoder().decode(Config.self, from: data)
        #expect(!saved.installsUpdates && saved.notifiesUpdates && saved.checkForUpdates && saved == config)
        #expect((try JSONSerialization.jsonObject(with: data) as? [String: Any])?["installsUpdates"] as? Bool == false)
        #expect(Config.allKeys.contains("installsUpdates"))
    }

    @Test func installingUpdatesSyncsAsNotifyingDoes() {
        var off = Config.default
        off.installsUpdates = false
        var on = Config.default
        on.installsUpdates = true
        let category = ICloudSync.category(of: "installsUpdates")
        #expect(category != nil && category == ICloudSync.category(of: "notifiesUpdates"))
        #expect(ICloudSync.values(of: on, in: [.settings])["installsUpdates"] == .bool(true))
        #expect(ICloudSync.values(of: off, in: [.settings])["installsUpdates"] == .bool(false))
    }
}

extension SettingsServiceTests {
    @Test func theInstallSwitchIsMacOnlyBetweenCheckingAndNotifying() throws {
        let (mac, url) = try service(#"{"provider": "anthropic"}"#, platform: .mac)
        defer { try? FileManager.default.removeItem(at: url.deletingLastPathComponent()) }
        let general = try #require(mac.document().sections.first { $0.id == "general" }).fields.map(\.id)
        let checking = try #require(general.firstIndex(of: "checkForUpdates"))
        #expect(Array(general.dropFirst(checking).prefix(3)) == ["checkForUpdates", "installsUpdates", "notifiesUpdates"])
        let field = try #require(mac.document().field("installsUpdates"))
        #expect(field.kind == .toggle && field.value == .bool(true) && !field.label.isEmpty)
        #expect((try? mac.set("installsUpdates", to: .bool(false)).get()) != nil)
        #expect(try !Config.load(from: url).installsUpdates && mac.document().field("installsUpdates")?.value == .bool(false))
        #expect((try? mac.set("checkForUpdates", to: .bool(false)).get()) != nil)
        #expect(mac.document().field("installsUpdates") == nil)
        let (windows, folder) = try service(#"{"provider": "anthropic"}"#)
        defer { try? FileManager.default.removeItem(at: folder.deletingLastPathComponent()) }
        #expect(!ids(windows.document()).contains("installsUpdates"))
    }

    @Test func theCheckingHelpNoLongerSaysOnlyAClickInstalls() async throws {
        let (mac, url) = try service(#"{"provider": "anthropic", "uiLanguage": "en"}"#, platform: .mac)
        defer { try? FileManager.default.removeItem(at: url.deletingLastPathComponent()) }
        let english = await withInterfaceLanguage("en") { mac.document() }
        let help = try #require(english.field("checkForUpdates")?.help)
        #expect(!help.contains("click Update"))
        let chinese = await withInterfaceLanguage("zh-Hans") { mac.document() }
        let chineseHelp = try #require(chinese.field("checkForUpdates")?.help)
        #expect(!chineseHelp.contains("才会安装"))
    }
}

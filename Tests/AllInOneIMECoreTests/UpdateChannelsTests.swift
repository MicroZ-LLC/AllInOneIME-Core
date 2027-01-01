import AllInOneIMETestSupport
import CryptoKit
import Foundation
import Testing
@testable import AllInOneIMECore

struct UpdateChannelsTests {
    struct Feeds {
        let stable = TestUpdateServer()
        var betaURL: URL { stable.manifestURL.deletingLastPathComponent().appending(path: "beta.json") }

        func serveBeta(_ version: String, minimumSystem: String = "14.0", signer: Curve25519.Signing.PrivateKey? = nil) throws {
            let data = try JSONSerialization.data(withJSONObject: stable.manifest(version: version, minimumSystem: minimumSystem),
                                                  options: [.sortedKeys])
            LibraryStubProtocol.serve(betaURL.absoluteString, data)
            LibraryStubProtocol.serve(betaURL.absoluteString + ".sig",
                                      Data(try (signer ?? stable.key).signature(for: data).base64EncodedString().utf8))
        }
    }

    @Test func aMacOutsideTheBetaNeverAsksForIt() async throws {
        let feeds = Feeds()
        try feeds.stable.serve(feeds.stable.manifest(version: "0.7.9"))
        try feeds.serveBeta("0.8.0")
        let found = try await feeds.stable.updater(current: "0.7.9").latest(beta: nil)
        #expect(found.manifest.version == "0.7.9" && found.availability == .upToDate && !found.isBeta)
        #expect(!LibraryStubProtocol.asked(host: "127.0.0.1").contains(feeds.betaURL.absoluteString))
    }

    @Test func aMacInTheBetaGetsTheNewerOfTheTwo() async throws {
        let feeds = Feeds()
        let updater = feeds.stable.updater(current: "0.7.9")
        try feeds.stable.serve(feeds.stable.manifest(version: "0.7.9"))
        try feeds.serveBeta("0.8.0")
        let beta = try await updater.latest(beta: feeds.betaURL)
        #expect(beta.manifest.version == "0.8.0" && beta.availability == .available && beta.isBeta)
        #expect(try Updater.verify(manifest: beta.data, signature: beta.signature, publicKey: updater.publicKey) == beta.manifest)
        for version in ["0.8.0", "0.8.1"] {
            try feeds.stable.serve(feeds.stable.manifest(version: version))
            let stable = try await updater.latest(beta: feeds.betaURL)
            #expect(stable.manifest.version == version && !stable.isBeta)
        }
    }

    @Test func leavingTheBetaKeepsItsVersionUntilAStableOneIsNewer() async throws {
        let feeds = Feeds()
        let updater = feeds.stable.updater(current: "0.8.1")
        for (stable, availability) in [("0.7.9", UpdateAvailability.upToDate), ("0.8.1", .upToDate), ("0.8.2", .available)] {
            try feeds.stable.serve(feeds.stable.manifest(version: stable))
            #expect(try await updater.latest(beta: nil).availability == availability, "\(stable)")
        }
    }

    @Test func onlyAHigherVersionUpdatesABuildHandedOutBeforeNotAHigherBuildNumber() async throws {
        let feeds = Feeds()
        let updater = feeds.stable.updater(current: "0.8.0")
        for (version, availability) in [("0.8.0", UpdateAvailability.upToDate), ("0.8.0-beta.2", .upToDate), ("0.8.0.1", .available)] {
            try feeds.stable.serve(feeds.stable.manifest(version: version, build: "99"))
            #expect(try await updater.latest(beta: nil).availability == availability, "\(version)")
        }
    }

    @Test func aBetaThisMacCantRunLeavesTheStableUpdate() async throws {
        let feeds = Feeds()
        try feeds.stable.serve(feeds.stable.manifest(version: "0.8.0"))
        try feeds.serveBeta("0.9.0", minimumSystem: "99.0")
        let found = try await feeds.stable.updater(current: "0.7.9").latest(beta: feeds.betaURL)
        #expect(found.manifest.version == "0.8.0" && found.availability == .available && !found.isBeta)
    }

    @Test func aMissingOrBrokenBetaNeverHoldsAStableUpdateBack() async throws {
        let feeds = Feeds()
        try feeds.stable.serve(feeds.stable.manifest(version: "0.8.0"))
        #expect(try await feeds.stable.updater(current: "0.8.0").latest(beta: feeds.betaURL).availability == .upToDate)
        try feeds.serveBeta("0.9.0", signer: Curve25519.Signing.PrivateKey())
        #expect(try await feeds.stable.updater(current: "0.7.9").latest(beta: feeds.betaURL).manifest.version == "0.8.0")
        await #expect(throws: UpdateError.badSignature) {
            try await feeds.stable.updater(current: "0.8.0").latest(beta: feeds.betaURL)
        }
    }

    @Test(arguments: ["sha256", "size", "url"])
    func aSignedBetaThatCouldNeverBeDownloadedLeavesTheStableUpdate(_ field: String) async throws {
        let feeds = Feeds()
        try feeds.stable.serve(feeds.stable.manifest(version: "0.8.0"))
        var fields = feeds.stable.manifest(version: "0.9.0")
        fields[field] = field == "size" ? 0 : "http://example.com/beta.zip"
        let data = try JSONSerialization.data(withJSONObject: fields)
        LibraryStubProtocol.serve(feeds.betaURL.absoluteString, data)
        LibraryStubProtocol.serve(feeds.betaURL.absoluteString + ".sig",
                                  Data(try feeds.stable.key.signature(for: data).base64EncodedString().utf8))
        #expect(try await feeds.stable.updater(current: "0.7.9").latest(beta: feeds.betaURL).manifest.version == "0.8.0")
    }

    @Test func theInstallIDIsSentOnceNotWithTheBetasRequest() async throws {
        let feeds = Feeds()
        try feeds.stable.serve(feeds.stable.manifest(version: "0.7.9"))
        try feeds.serveBeta("0.8.0")
        _ = try await feeds.stable.updater(current: "0.7.9", installID: "0123456789abcdef").latest(beta: feeds.betaURL)
        #expect(LibraryStubProtocol.userAgent(feeds.stable.base + "update.json") == "AllInOneIME/0.7.9 (install 0123456789abcdef)")
        #expect(LibraryStubProtocol.userAgent(feeds.betaURL.absoluteString)?.contains("install") != true)
    }

    @Test func theBetaIsOffUnlessTurnedOnAndStaysOnThisMac() throws {
        #expect(!Config.default.betaUpdates && !Config.fresh.betaUpdates)
        let before = try JSONDecoder().decode(Config.self, from: Data(#"{"provider": "anthropic"}"#.utf8))
        #expect(!before.betaUpdates)
        #expect((try JSONSerialization.jsonObject(with: JSONEncoder().encode(before)) as? [String: Any])?["betaUpdates"] == nil)
        var config = Config.default
        config.betaUpdates = true
        let saved = try JSONDecoder().decode(Config.self, from: JSONEncoder().encode(config))
        #expect(saved.betaUpdates && saved == config)
        #expect(ICloudSync.neverSynced.contains("betaUpdates"))
        #expect(ICloudSync.values(of: config, in: Set(ICloudSync.Category.allCases))["betaUpdates"] == nil)
    }
}

extension SettingsServiceTests {
    @Test func theBetaSwitchStaysWhenCheckingIsOff() throws {
        let (mac, url) = try service(#"{"provider": "anthropic"}"#, platform: .mac)
        defer { try? FileManager.default.removeItem(at: url.deletingLastPathComponent()) }
        #expect(mac.document().field("betaUpdates")?.value == .bool(false))
        #expect((try? mac.set("betaUpdates", to: .bool(true)).get()) != nil)
        #expect((try? mac.set("checkForUpdates", to: .bool(false)).get()) != nil)
        #expect(try Config.load(from: url).betaUpdates && mac.document().field("betaUpdates")?.value == .bool(true))
        let (windows, folder) = try service(#"{"provider": "anthropic"}"#)
        defer { try? FileManager.default.removeItem(at: folder.deletingLastPathComponent()) }
        #expect(!ids(windows.document()).contains("betaUpdates"))
        windows.updates = UpdateSettings(version: "0.8.0", state: { .unknown }, perform: { _ in nil })
        #expect((try? windows.set("betaUpdates", to: .bool(true)).get()) != nil)
        #expect((try? windows.set("checkForUpdates", to: .bool(false)).get()) != nil)
        #expect(try Config.load(from: folder).betaUpdates && windows.document().field("betaUpdates")?.value == .bool(true))
    }
}

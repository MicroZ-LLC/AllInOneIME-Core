import AllInOneIMETestSupport
import CryptoKit
import Foundation
#if canImport(FoundationNetworking)
import FoundationNetworking
#endif
import Testing
@testable import AllInOneIMECore

final class UnreachableManifestStub: URLProtocol, @unchecked Sendable {
    static let file = "unreachable-beta.json"

    override class func canInit(with request: URLRequest) -> Bool { request.url?.lastPathComponent == file }
    override class func canonicalRequest(for request: URLRequest) -> URLRequest { request }
    override func startLoading() { client?.urlProtocol(self, didFailWithError: URLError(.cannotConnectToHost)) }
    override func stopLoading() {}
}

struct BetaUpdatesAcceptanceTests {
    enum BrokenBeta: String, CaseIterable, Sendable {
        case missing, unsigned, signedByAnotherKey, signedForAnotherManifest, notAManifest, ofALaterFormat, serverError, unreachable, forANewerMacOS
    }

    let server = TestUpdateServer()

    var stableFiles: [String] { ["update.json", "update.json.sig"].map { server.base + $0 } }
    var betaFiles: [String] { ["update-beta.json", "update-beta.json.sig"].map { server.base + $0 } }

    func betaURL(_ file: String = "update-beta.json") throws -> URL { try #require(URL(string: server.base + file)) }

    func asked() -> [String] { LibraryStubProtocol.asked(host: "127.0.0.1").filter { $0.hasPrefix(server.base) } }

    func signature(of data: Data, by key: Curve25519.Signing.PrivateKey? = nil) throws -> Data {
        Data(try (key ?? server.key).signature(for: data).base64EncodedString().utf8)
    }

    @discardableResult
    func serveBeta(_ fields: [String: Any]) throws -> Data {
        let data = try JSONSerialization.data(withJSONObject: fields, options: [.sortedKeys])
        LibraryStubProtocol.serve(betaFiles[0], data)
        LibraryStubProtocol.serve(betaFiles[1], try signature(of: data))
        return data
    }

    func serve(_ broken: BrokenBeta) throws -> URL {
        let good = try JSONSerialization.data(withJSONObject: server.manifest(version: "0.9.0"), options: [.sortedKeys])
        switch broken {
        case .missing: break
        case .unsigned: LibraryStubProtocol.serve(betaFiles[0], good)
        case .signedByAnotherKey:
            LibraryStubProtocol.serve(betaFiles[0], good)
            LibraryStubProtocol.serve(betaFiles[1], try signature(of: good, by: Curve25519.Signing.PrivateKey()))
        case .signedForAnotherManifest:
            LibraryStubProtocol.serve(betaFiles[0], good)
            LibraryStubProtocol.serve(betaFiles[1], try signature(of: Data("another".utf8)))
        case .notAManifest:
            let page = Data("<html>Not here</html>".utf8)
            LibraryStubProtocol.serve(betaFiles[0], page)
            LibraryStubProtocol.serve(betaFiles[1], try signature(of: page))
        case .ofALaterFormat:
            var fields = server.manifest(version: "0.9.0")
            fields["schema"] = 2
            try serveBeta(fields)
        case .serverError: LibraryStubProtocol.serve(betaFiles[0], Data("Oops".utf8), status: 500)
        case .unreachable: return try betaURL(UnreachableManifestStub.file)
        case .forANewerMacOS: try serveBeta(server.manifest(version: "0.9.0", minimumSystem: "99.0"))
        }
        return try betaURL()
    }

    @Test func p1_offAsksForTheStableManifestAndItsSignatureOnly() async throws {
        try server.serve(server.manifest(version: "0.8.0"))
        try serveBeta(server.manifest(version: "0.9.0"))
        let found = try await server.updater(current: "0.7.9").latest(beta: nil)
        #expect(found.manifest.version == "0.8.0" && found.availability == .available && !found.isBeta)
        #expect(asked().sorted() == stableFiles)
    }

    @Test(arguments: [("0.9.0", "0.10.0", true), ("0.10.0", "0.9.0", false), ("0.9.0", "0.9.0", false), ("0.9.1", "0.9.0", false)])
    func p2_onOffersTheNewerOfTheTwoAndTheStableOneWhenTheyAreTheSame(stable: String, beta: String, offersBeta: Bool) async throws {
        try server.serve(server.manifest(version: stable, build: "100"))
        try serveBeta(server.manifest(version: beta, build: "200"))
        let found = try await server.updater(current: "0.8.0").latest(beta: betaURL())
        #expect(found.isBeta == offersBeta && found.availability == .available)
        #expect(found.manifest.version == (offersBeta ? beta : stable) && found.manifest.build == (offersBeta ? "200" : "100"))
        #expect(Set(asked()) == Set(stableFiles + betaFiles))
    }

    @Test func p2_aPromotedBetaIsTheStableUpdate() async throws {
        let beta = try serveBeta(server.manifest(version: "0.9.0"))
        LibraryStubProtocol.serve(stableFiles[0], beta)
        LibraryStubProtocol.serve(stableFiles[1], try signature(of: beta))
        for url in [try betaURL(), nil] {
            let found = try await server.updater(current: "0.8.0").latest(beta: url)
            #expect(found.manifest.version == "0.9.0" && found.availability == .available && !found.isBeta && found.data == beta)
        }
    }

    @Test(arguments: BrokenBeta.allCases)
    func p3_aBetaThatCantBeUsedLeavesTheStableUpdate(_ broken: BrokenBeta) async throws {
        try server.serve(server.manifest(version: "0.8.0"))
        let url = try serve(broken), updater = server.updater(current: "0.7.9")
        updater.configuration.protocolClasses = [UnreachableManifestStub.self, LibraryStubProtocol.self]
        let found = try await updater.latest(beta: url)
        #expect(found.manifest.version == "0.8.0" && found.availability == .available && !found.isBeta)
        #expect(try updater.archiveURL(found.manifest).absoluteString == found.manifest.url)
    }

    @Test func p4_aMacThatLeftTheBetaIsNeverGivenAnOlderVersion() async throws {
        let updater = server.updater(current: "0.9.0")
        try server.serve(server.manifest(version: "0.8.5", build: "999"))
        let older = try await updater.latest(beta: nil)
        #expect(older.availability == .upToDate)
        #expect(throws: UpdateError.notNewer("0.8.5")) { try updater.archiveURL(older.manifest) }
        try server.serve(server.manifest(version: "0.9.1"))
        #expect(try await updater.latest(beta: nil).availability == .available)
    }

    @Test func p6_theInstallIDGoesWithTheStableManifestOnly() async throws {
        let id = "0123456789abcdef"
        try server.serve(server.manifest(version: "0.8.0"))
        try serveBeta(server.manifest(version: "0.9.0"))
        _ = try await server.updater(current: "0.7.9", installID: id).latest(beta: betaURL())
        #expect(Set(asked()) == Set(stableFiles + betaFiles))
        #expect(LibraryStubProtocol.userAgent(stableFiles[0])?.contains(id) == true)
        for file in betaFiles + [stableFiles[1]] { #expect(LibraryStubProtocol.userAgent(file)?.contains(id) != true, "\(file)") }
    }

    @Test func theSwitchNeverLeavesThisMacNorComesFromAnother() throws {
        let world = ICAWorld()
        let a = world.mac("A") { ($0.betaUpdates, $0.maxTokens) = (true, 1234) }
        let b = world.mac("B")
        a.sync(at: 10)
        b.sync(at: 20)
        a.sync(at: 30)
        #expect(b.config.maxTokens == 1234, "the run didn't sync at all")
        #expect(a.config.betaUpdates && !b.config.betaUpdates && b.file["betaUpdates"] == nil)
        #expect(!world.everything.contains("betaUpdates"))
        world.put(["maxTokens": 2222, "betaUpdates": true], at: ICA.t(40))
        b.sync(at: 50)
        #expect(b.config.maxTokens == 2222, "settings.json wasn't read")
        #expect(!b.config.betaUpdates && b.file["betaUpdates"] == nil)
    }
}

extension SettingsServiceTests {
    @Test func theBetaSwitchIsInTheConfigFileOnlyWhileItIsOn() throws {
        let (mac, url) = try service(#"{"provider": "anthropic"}"#, platform: .mac)
        defer { try? FileManager.default.removeItem(at: url.deletingLastPathComponent()) }
        func file() throws -> [String: Any] {
            try #require(try JSONSerialization.jsonObject(with: Data(contentsOf: url)) as? [String: Any])
        }
        #expect((try? mac.set("betaUpdates", to: .bool(true)).get()) != nil)
        #expect(try file()["betaUpdates"] as? Bool == true)
        #expect((try? mac.set("betaUpdates", to: .bool(false)).get()) != nil)
        #expect(try !file().keys.contains("betaUpdates"))
        #expect(try !Config.load(from: url).betaUpdates)
    }

    @Test func theBetaSwitchHasItsNameInBothLanguagesOnTheMacsGeneralPage() throws {
        for (language, label) in [("en", "Get beta updates"), ("zh", "接收 beta 更新")] {
            let file = #"{"provider": "anthropic", "checkForUpdates": false, "uiLanguage": "\#(language)"}"#
            let (mac, url) = try service(file, platform: .mac)
            defer { try? FileManager.default.removeItem(at: url.deletingLastPathComponent()) }
            let document = mac.document()
            let general = try #require(document.sections.first { $0.id == "general" })
            let field = try #require(general.fields.first { $0.id == "betaUpdates" })
            #expect(field.kind == .toggle && field.label == label && field.value == .bool(false) && field.platforms == [.mac])
            #expect(field.help?.isEmpty == false)
        }
    }

    @Test func theBetaSwitchHasTheSameNamesOnWindowsWhenTheEngineUpdatesItself() throws {
        for (language, label) in [("en", "Get beta updates"), ("zh", "接收 beta 更新")] {
            for (member, on) in [("", false), (#", "betaUpdates": false"#, false), (#", "betaUpdates": true"#, true)] {
                let file = #"{"provider": "anthropic", "checkForUpdates": false, "uiLanguage": "\#(language)"\#(member)}"#
                let (windows, url) = try service(file)
                defer { try? FileManager.default.removeItem(at: url.deletingLastPathComponent()) }
                windows.updates = UpdateSettings(version: "0.8.0", state: { .unknown }, perform: { _ in nil })
                let document = windows.document()
                let fields = document.sections.flatMap(\.fields).filter { $0.id == "betaUpdates" }
                let field = try #require(fields.first)
                #expect(document.platform == .windows && fields.count == 1)
                #expect(field.kind == .toggle && field.label == label && field.value == .bool(on) && field.platforms == [.windows])
                #expect(field.help?.isEmpty == false)
            }
        }
    }

    @Test func theBetaSwitchOnWindowsIsInTheConfigFileOnlyWhileItIsOn() throws {
        let (windows, url) = try service(#"{"provider": "anthropic"}"#)
        defer { try? FileManager.default.removeItem(at: url.deletingLastPathComponent()) }
        windows.updates = UpdateSettings(version: "0.8.0", state: { .unknown }, perform: { _ in nil })
        func file() throws -> [String: Any] {
            try #require(try JSONSerialization.jsonObject(with: Data(contentsOf: url)) as? [String: Any])
        }
        #expect((try? windows.set("betaUpdates", to: .bool(true)).get()) != nil)
        #expect(try file()["betaUpdates"] as? Bool == true)
        #expect(windows.document().field("betaUpdates")?.value == .bool(true))
        #expect((try? windows.set("betaUpdates", to: .bool(false)).get()) != nil)
        #expect(try !file().keys.contains("betaUpdates"))
        #expect(windows.document().field("betaUpdates")?.value == .bool(false))
    }

    @Test(arguments: [true, false])
    func windowsHasNoBetaSwitchWhenTheEngineDoesntUpdateItself(value: Bool) throws {
        let (windows, url) = try service(#"{"provider": "anthropic", "betaUpdates": true}"#)
        defer { try? FileManager.default.removeItem(at: url.deletingLastPathComponent()) }
        let before = try Data(contentsOf: url)
        #expect(!ids(windows.document()).contains("betaUpdates"))
        guard case let .failure(problem) = windows.set("betaUpdates", to: .bool(value)) else {
            Issue.record("Windows took a setting it doesn't have")
            return
        }
        #expect(problem.code == .unknownField)
        #expect(try Data(contentsOf: url) == before)
    }
}

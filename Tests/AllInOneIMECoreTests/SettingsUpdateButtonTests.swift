import AllInOneIMETestSupport
import Foundation
import Testing
@testable import AllInOneIMECore

struct SettingsRig {
    let service: SettingsService
    let url: URL

    init(_ members: String = "", platform: SettingsPlatform = .windows, secrets: APIKeys.Keychain = .inMemory()) throws {
        let folder = TestScratch.temporary("settings-rig-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        url = folder.appendingPathComponent("config.json")
        let own = #""uiLanguage": "en", "extensionFolders": []"#
        try Data("{\(members.isEmpty ? own : own + ", " + members)}".utf8).write(to: url)
        let library = PluginLibrary(directory: folder.appendingPathComponent("plugins", isDirectory: true))
        service = SettingsService(store: SettingsStore(configURL: url), platform: platform, library: library, secrets: secrets)
        service.extensionSourcesFolder = folder.appendingPathComponent("sources", isDirectory: true)
        service.keySource = { _ in .none }
    }

    var ids: Set<String> { Set(service.document().sections.flatMap { $0.fields.map(\.id) }) }

    func config() throws -> Config { try Config.load(from: url) }

    func field(_ id: String) -> SettingsDocument.Field? { service.document().field(id) }

    func choices(_ id: String) -> [SettingsDocument.Choice] { (field(id)?.choices ?? []).filter { $0.disabled != true } }

    func offered(_ id: String) -> [String] { choices(id).compactMap(\.value.string) }

    func set(_ id: String, _ value: AIConfig.JSONValue) -> SettingsProblem? { Self.problem(service.set(id, to: value)) }

    func perform(_ id: String, _ name: String) async -> SettingsProblem? {
        Self.problem(await service.perform(SettingsAction(field: id, name: name)))
    }

    static func problem<T>(_ result: Result<T, SettingsProblem>) -> SettingsProblem? {
        if case let .failure(problem) = result { return problem }
        return nil
    }
}

@Suite(MemorySecrets())
struct SettingsUpdateButtonTests {
    typealias State = UpdateSettings.State

    struct Shown: Sendable, CustomTestStringConvertible {
        var state: State
        var action: String
        var status: String?
        var names: [String] = []
        var testDescription: String { "\(state)" }
    }

    static let shown = [
        Shown(state: .unknown, action: "check"),
        Shown(state: .upToDate, action: "check", status: "up to date"),
        Shown(state: .checking, action: "check", status: "Checking"),
        Shown(state: .available("0.8.0"), action: "update", names: ["0.7.9", "0.8.0"]),
        Shown(state: .downloading("0.8.0", 0.42), action: "update", status: "42%", names: ["0.7.9", "0.8.0"]),
        Shown(state: .installing("0.8.0"), action: "update", names: ["0.7.9", "0.8.0"]),
        Shown(state: .failed("No disk space", version: "0.8.0"), action: "update", status: "No disk space"),
        Shown(state: .failed("No connection", version: nil), action: "check", status: "No connection"),
    ]

    func updates(_ state: State, _ perform: @escaping @Sendable (String) async -> String? = { _ in nil }) -> UpdateSettings {
        UpdateSettings(version: "0.7.9", state: { state }, perform: perform)
    }

    func rig(_ state: State, _ perform: @escaping @Sendable (String) async -> String? = { _ in nil }) throws -> SettingsRig {
        let rig = try SettingsRig()
        rig.service.updates = updates(state, perform)
        return rig
    }

    @Test func windowsHasTheUpdateFieldsOnlyFromAnEngineThatUpdatesItself() throws {
        let fields: Set = ["update", "checkForUpdates", "installsUpdates", "sendsInstallID"]
        let rig = try SettingsRig()
        #expect(rig.ids.isDisjoint(with: fields))
        #expect(rig.set("checkForUpdates", .bool(false))?.code == .unknownField)
        rig.service.updates = updates(.unknown)
        #expect(fields.isSubset(of: rig.ids) && !rig.ids.contains("notifiesUpdates"))
        #expect(rig.field("update")?.kind == .button)
        rig.service.updates = nil
        #expect(rig.ids.isDisjoint(with: fields))
    }

    @Test(arguments: [false, true])
    func theMacKeepsItsOwnSwitchesAndHasNoButton(given: Bool) throws {
        let rig = try SettingsRig(platform: .mac)
        let before = rig.service.document()
        if given { rig.service.updates = updates(.available("0.8.0")) }
        #expect(!rig.ids.contains("update"))
        for id in ["checkForUpdates", "installsUpdates", "notifiesUpdates"] {
            #expect(rig.field(id)?.value == .bool(true), "\(id)")
        }
        #expect(rig.service.document() == before)
        #expect(rig.set("checkForUpdates", .bool(false)) == nil)
        #expect(try !rig.config().checkForUpdates)
    }

    @Test(arguments: ["checkForUpdates", "installsUpdates", "sendsInstallID"])
    func eachSwitchIsOnUntilTurnedOffAndSaved(id: String) throws {
        let rig = try rig(.unknown)
        func saved() throws -> Bool {
            let config = try rig.config()
            return ["checkForUpdates": config.checkForUpdates, "installsUpdates": config.installsUpdates,
                    "sendsInstallID": config.sendsInstallID][id] ?? false
        }
        #expect(try rig.field(id)?.value == .bool(true) && saved())
        for on in [false, true] {
            #expect(rig.set(id, .bool(on)) == nil)
            #expect(try rig.field(id)?.value == .bool(on) && saved() == on)
        }
    }

    @Test func installingByItselfIsOfferedOnlyWhileChecking() throws {
        let rig = try rig(.unknown)
        #expect(rig.set("checkForUpdates", .bool(false)) == nil)
        #expect(!rig.ids.contains("installsUpdates") && rig.ids.isSuperset(of: ["update", "checkForUpdates", "sendsInstallID"]))
        #expect(rig.set("installsUpdates", .bool(false))?.code == .unknownField)
        #expect(rig.set("checkForUpdates", .bool(true)) == nil)
        #expect(rig.field("installsUpdates")?.value == .bool(true))
    }

    @Test(arguments: shown)
    func theButtonSaysWhereTheUpdateIs(shown: Shown) throws {
        let button = try #require(try rig(shown.state).field("update"))
        #expect(button.actions == [shown.action])
        if let status = shown.status { #expect(button.status?.contains(status) == true, "\(button.status ?? "none")") }
        for name in shown.names { #expect(button.label.contains(name), "\(button.label)") }
    }

    @Test(arguments: shown)
    func onlyTheActionOfferedNowReachesTheEngine(shown: Shown) async throws {
        let heard = Locked<[String]>(initialState: [])
        let rig = try rig(shown.state) { name in
            heard.withLock { $0.append(name) }
            return nil
        }
        let other = shown.action == "check" ? "update" : "check"
        #expect(await rig.perform("update", other)?.code == .notChangeable)
        #expect(heard.withLock { $0 }.isEmpty)
        #expect(await rig.perform("update", shown.action) == nil)
        #expect(heard.withLock { $0 } == [shown.action])
    }

    @Test(arguments: [(State.unknown, "check"), (.available("0.8.0"), "update")])
    func whatWentWrongIsAProblem(state: State, name: String) async throws {
        let problem = try #require(await rig(state) { "\($0) went wrong" }.perform("update", name))
        #expect(problem == SettingsProblem(.failed, field: "update", message: "\(name) went wrong"))
    }

    @Test(arguments: ["check", "update"])
    func bothTakeAWhile(name: String) {
        #expect(SettingsService.takesAWhile(SettingsAction(field: "update", name: name)))
    }

    @Test func aDownloadUnderWayIsShownAndCanBeCancelled() async throws {
        let (started, starting) = AsyncStream<Void>.makeStream()
        let rig = try rig(.available("0.8.0")) { _ in
            starting.yield()
            try? await Task.sleep(nanoseconds: 60_000_000_000)
            return "stopped"
        }
        let run = Task { await rig.perform("update", "update") }
        for await _ in started { break }
        let running = try #require(rig.field("update"))
        #expect(running.running == true && running.actions?.contains("cancel") == true)
        #expect(SettingsRig.problem(rig.service.performNow(SettingsAction(field: "update", name: "cancel"))) == nil)
        #expect(await run.value?.code == .cancelled)
        #expect(rig.field("update")?.running != true && rig.field("update")?.actions == ["update"])
    }

    @Test func aStateThatChangedBringsANewRevision() throws {
        let state = Locked<State>(initialState: .checking), heard = Locked<[UInt64]>(initialState: [])
        let rig = try SettingsRig()
        rig.service.updates = UpdateSettings(version: "0.7.9", state: { state.withLock { $0 } }, perform: { _ in nil })
        rig.service.changed = { revision in heard.withLock { $0.append(revision) } }
        let before = rig.service.revision
        #expect(rig.field("update")?.actions == ["check"] && rig.service.revision == before)
        state.withLock { $0 = .available("0.8.0") }
        rig.service.statusesChanged()
        #expect(rig.service.revision > before && heard.withLock { $0 } == [rig.service.revision])
        #expect(rig.field("update")?.actions == ["update"])
    }

    @Test(arguments: [nil, "AllInOneIME-Windows"], ["0123456789abcdef", "0123456789ABCDEF", "", nil])
    func theManifestsRequestNamesTheProduct(product: String?, id: String?) throws {
        let url = try #require(URL(string: "http://127.0.0.1/update.json"))
        var updater = Updater(manifestURL: url, currentVersion: "0.7.9", installID: id)
        if let product { updater.product = product }
        let agent = "\(product ?? "AllInOneIME")/0.7.9 (install 0123456789abcdef)"
        #expect(updater.manifestUserAgent == (id == "0123456789abcdef" ? agent : nil))
    }
}

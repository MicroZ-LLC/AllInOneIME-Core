import Foundation
import Testing
@testable import AllInOneIMECore

@Suite("A pack is switched when the app says so: the Korean and the Hindi pack", .serialized)
struct PackSwitchOtherPacksAcceptanceTests {
    typealias Caller = PackSwitchRig.Caller

    static let packs = [LanguagePack.koreanHangul, .hindiPhonetic]

    private static func isInvalidContent(_ error: LanguagePackError?) -> Bool {
        guard case .invalidContent = error else { return false }
        return true
    }

    enum Broken: String, Sendable, CaseIterable, CustomTestStringConvertible {
        case isEmpty, isNoJSON, isAList, hasNoContent, lacksAPart, hasANumberForAPart, isCutOff
        var testDescription: String { "the table \(rawValue)" }

        func table(of pack: LanguagePack) throws -> String {
            let whole = try PackSwitchOtherPacksAcceptanceTests.table(of: pack), part = pack == .koreanHangul ? "finals" : "vowels"
            switch self {
            case .isEmpty: return ""
            case .isNoJSON: return "keys: a, b, c"
            case .isAList: return "[\(whole)]"
            case .hasNoContent: return "{}"
            case .isCutOff: return String(whole.prefix(whole.count / 2))
            case .lacksAPart: return try changing(whole) { $0[part] = nil }
            case .hasANumberForAPart: return try changing(whole) { $0[part] = 27 }
            }
        }
    }

    private static func table(of pack: LanguagePack) throws -> String {
        try PackSwitchRig.files(pack, "1.1.0")[try #require(pack.requiredFiles.last)] ?? ""
    }

    private static func changing(_ table: String, _ change: (inout [String: Any]) -> Void) throws -> String {
        var parts = try #require(try JSONSerialization.jsonObject(with: Data(table.utf8)) as? [String: Any])
        change(&parts)
        return String(decoding: try JSONSerialization.data(withJSONObject: parts), as: UTF8.self)
    }

    @Test(arguments: packs, Broken.allCases)
    func aTableThatCannotBeReadIsRefusedBeforeAnythingIsSwitched(pack: LanguagePack, broken: Broken) async throws {
        try await isRefusedBeforeAnythingIsSwitched(broken.table(of: pack), of: pack)
    }

    enum Miscounted: String, Sendable, CaseIterable, CustomTestStringConvertible {
        case oneTooFew, oneTooMany, thousandsTooMany
        var testDescription: String { rawValue }

        func letters(_ whole: String) -> String {
            switch self {
            case .oneTooFew: return String(whole.dropLast())
            case .oneTooMany: return whole + "ㅿ"
            case .thousandsTooMany: return String(repeating: "ㅿ", count: 4_000) + whole
            }
        }
    }

    @Test(arguments: ["initials", "medials", "finals"], Miscounted.allCases)
    func aKoreanTableWithoutExactlyTheLettersOfASyllableIsRefusedBeforeAnythingIsSwitched(part: String, miscounted: Miscounted) async throws {
        let table = try Self.changing(Self.table(of: .koreanHangul)) { $0[part] = miscounted.letters($0[part] as? String ?? "") }
        try await isRefusedBeforeAnythingIsSwitched(table, of: .koreanHangul)
        try await leavesNothingAtAFirstInstall(table, of: .koreanHangul)
    }

    private func isRefusedBeforeAnythingIsSwitched(_ table: String, of pack: LanguagePack) async throws {
        let rig = try PackSwitchRig(pack)
        defer { rig.cleanUp() }
        try rig.offer(rig.publish("1.1.0", adding: [#require(pack.requiredFiles.last): table]))
        let before = rig.everything, library = try rig.library()
        let clicked = await #expect(throws: LanguagePackError.self) { try await rig.click() }
        let installed = await #expect(throws: LanguagePackError.self) { try await rig.here { try await library.install(pack) } }
        #expect(Self.isInvalidContent(clicked) && Self.isInvalidContent(installed), "with an app and without one")
        #expect(rig.changes(since: before) == [])
        #expect(try await rig.run() == .failed)
        #expect(rig.changes(since: before) == [rig.recordName])
        #expect(rig.record?.target == "1.1.0" && rig.record?.failures == 1 && rig.record?.refused != true, "it counts as a failed download")
        #expect(rig.shell.count(.types) == 0 && rig.shell.count(.swap) == 0 && rig.shell.count(.reload) == 0, "\(rig.shell.diary)")
    }

    @Test(arguments: packs)
    func aFirstInstallWithATableThatCannotBeReadLeavesNothing(pack: LanguagePack) async throws {
        try await leavesNothingAtAFirstInstall("{}", of: pack)
    }

    private func leavesNothingAtAFirstInstall(_ table: String, of pack: LanguagePack) async throws {
        let rig = try PackSwitchRig(pack, installed: nil)
        defer { rig.cleanUp() }
        try rig.offer(rig.publish("1.1.0", adding: [#require(pack.requiredFiles.last): table]))
        let error = await #expect(throws: LanguagePackError.self) { try await rig.click() }
        #expect(Self.isInvalidContent(error))
        #expect(rig.names == [] && rig.shell.count(.reload) == 0, "\(rig.names)")
    }

    @Test(arguments: packs)
    func theCheckOfAFolderAloneStillTakesATableItDoesNotRead(pack: LanguagePack) throws {
        let rig = try PackSwitchRig(pack)
        defer { rig.cleanUp() }
        let folder = rig.lib.root.appendingPathComponent("checked", isDirectory: true)
        let table = try #require(pack.requiredFiles.last), files = try PackSwitchRig.files(pack, "1.1.0").merging([table: "{}"]) { $1 }
        try PackSwitchRig.write(files, to: folder)
        #expect(throws: Never.self) { try LanguagePackStore.validate(folder, pack: pack) }
    }

    @Test(arguments: packs)
    func aPackWithoutATrialWaitsForQuietIsPutInPlaceAndLoadedAgain(pack: LanguagePack) async throws {
        let rig = try PackSwitchRig(pack)
        defer { rig.cleanUp() }
        let new = try rig.offerNew("1.1.0"), film = rig.film()
        rig.shell.waits(2)
        #expect(try await rig.run(app: rig.shell.app(trial: false)) == .installed(rig.installed(new)))
        #expect(rig.shell.diaryWithoutSwaps == ["index", "quiet", "archive 1.1.0", "quiet", "config", "index", "quiet", "quiet", "reload 1.1.0"])
        #expect(PackSwitchRig.showsNoTrial(film), "\(film.withLock { $0 })")
        #expect(rig.look == "live 1.1.0" && rig.holds(new.files) && rig.names == [pack.id], "\(rig.names)")
    }

    @Test(arguments: packs, [true, false])
    func aTrialOfOnePackTouchesNoOther(pack: LanguagePack, itTypes: Bool) async throws {
        let rig = try PackSwitchRig(pack)
        defer { rig.cleanUp() }
        let chinese = [".zh-pinyin.spare/install.json": "{}", ".zh-pinyin.autoupdate.json": "{}", "zh-pinyin/default.yaml": "config_version: 1"]
        try PackSwitchRig.write(chinese, to: rig.store.directory)
        let new = try rig.offerNew("1.1.0")
        rig.shell.answers(true, itTypes)
        #expect(try await rig.update(by: .silentUpdate) == itTypes)
        #expect(!rig.store.settle(pack))
        #expect(rig.look == (itTypes ? "live 1.1.0" : "live 1.0.0, refused 1.1.0") && rig.holds(itTypes ? new.files : rig.old))
        #expect(rig.everything.filter { $0.key.contains("zh-pinyin") && $0.value != "(no text)" } == chinese)
    }
}

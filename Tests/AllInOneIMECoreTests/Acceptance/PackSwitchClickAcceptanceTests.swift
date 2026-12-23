import Foundation
import Testing
@testable import AllInOneIMECore

@Suite("A pack is switched when the app says so: a click in Settings", .serialized)
struct PackSwitchClickAcceptanceTests {
    @Test func aClickTriesARefusedVersionAgainAtOnceAndForgetsTheRefusalWhenItTypes() async throws {
        let rig = try PackSwitchRig()
        defer { rig.cleanUp() }
        let bad = try await rig.refuse("1.1.0")
        rig.shell.on(.quiet) { Issue.record("a click waits for nobody") }
        rig.shell.on(.config) { Issue.record("a click doesn't look at the switch for updates") }
        rig.shell.answers(true, false)
        await #expect(throws: LanguagePackError.doesNotType(rig.pack.id)) { try await rig.click() }
        #expect(rig.look == "live 1.0.0, refused 1.1.0" && rig.holds(rig.old))
        #expect(try await rig.click() == rig.installed(bad))
        #expect(rig.look == "live 1.1.0" && rig.holds(bad.files) && rig.names == ["zh-pinyin"], "\(rig.names)")
        #expect(rig.shell.count(.types) == 4 && rig.shell.count(.quiet) == 0 && rig.shell.count(.config) == 0)
    }

    @Test func aClickIsNotHeldBackByAFailureOfTheLastHour() async throws {
        let rig = try PackSwitchRig()
        defer { rig.cleanUp() }
        let new = try rig.offerNew("1.1.0")
        try rig.keep(target: "1.1.0", failures: 3, hoursAgo: 0.5)
        #expect(try await rig.run() == .waiting)
        #expect(try await rig.click() == rig.installed(new))
        #expect(rig.look == "live 1.1.0" && rig.names == ["zh-pinyin"], "\(rig.names)")
    }

    @Test func theFailedTrialOfAClickIsToldInTheUsersLanguage() {
        let error = LanguagePackError.doesNotType("zh-pinyin")
        let texts = ["zh-Hans", "en"].map { language in UIText.$scopedLanguage.withValue(language) { error.localizedDescription } }
        #expect(texts == ["新版本在这台 Mac 上打不出字，继续用装着的版本",
                          "The new version did not type on this Mac; the installed one stays in use"])
    }

    @Test func aDamagedPackOfTheSameVersionIsReplacedWithoutATrialAndLoadedAgain() async throws {
        let missing = try #require(LanguagePack.chinesePinyin.ownFiles?.files.first)
        let rig = try PackSwitchRig(installed: "1.1.0", without: [missing])
        defer { rig.cleanUp() }
        let whole = try rig.offerNew("1.1.0")
        #expect(rig.store.lacksOwnFiles(rig.pack), "the control: the pack is damaged")
        #expect(try await rig.run() == .upToDate, "the silent update looks for a higher version only")
        rig.shell.startAgain()
        rig.shell.answers(true, false)
        let film = rig.film()
        #expect(try await rig.click() == rig.installed(whole))
        #expect(rig.shell.diaryWithoutSwaps == ["index", "archive 1.1.0", "reload 1.1.0"])
        #expect(PackSwitchRig.showsNoTrial(film), "\(film.withLock { $0 })")
        #expect(!rig.store.lacksOwnFiles(rig.pack) && rig.holds(whole.files) && rig.names == ["zh-pinyin"], "\(rig.names)")
    }

    @Test(arguments: [true, false])
    func aDamagedPackWithAHigherVersionGoesThroughTheTrialAsAnyOther(itTypes: Bool) async throws {
        let missing = try #require(LanguagePack.chinesePinyin.ownFiles?.files.first)
        let rig = try PackSwitchRig(installed: "1.1.0", without: [missing])
        defer { rig.cleanUp() }
        let new = try rig.offerNew("1.2.0")
        rig.shell.answers(true, itTypes)
        #expect(try await rig.update(by: .click) == itTypes)
        #expect(rig.shell.count(.types) == 2, "\(rig.shell.diary)")
        #expect(rig.look == (itTypes ? "live 1.2.0" : "live 1.1.0, refused 1.2.0") && rig.holds(itTypes ? new.files : rig.old))
    }

    @Test func aFirstInstallHasNoTrialAndIsLoadedOnceItIsInPlace() async throws {
        let rig = try PackSwitchRig(installed: nil)
        defer { rig.cleanUp() }
        let new = try rig.offerNew("1.1.0")
        rig.shell.answers(true, false)
        #expect(try await rig.click() == rig.installed(new))
        #expect(rig.shell.diaryWithoutSwaps == ["index", "archive 1.1.0", "reload 1.1.0"])
        #expect(rig.look == "live 1.1.0" && rig.holds(new.files) && rig.names == ["zh-pinyin"], "\(rig.names)")
    }

    @Test func aClickTellsHowFarTheDownloadIs() async throws {
        let rig = try PackSwitchRig(), log = ProgressLog()
        defer { rig.cleanUp() }
        _ = try rig.offerNew("1.1.0")
        try await rig.click { log.add($0) }
        #expect(log.all.last == 1 && log.all == log.all.sorted(), "\(log.all)")
    }

    enum Trouble: String, Sendable, CaseIterable { case unsignedIndex, nothingOffered, otherBytes, notInTheLibrary }

    @Test(arguments: Trouble.allCases)
    func aClickThatCannotGetThePackSaysWhyAndChangesNothing(_ trouble: Trouble) async throws {
        let rig = try PackSwitchRig()
        defer { rig.cleanUp() }
        var new = try rig.offerNew("1.1.0")
        switch trouble {
        case .unsignedIndex: rig.breakIndex()
        case .nothingOffered: try rig.offer()
        case .otherBytes: new.sha256 = String(repeating: "0", count: 64)
        case .notInTheLibrary: new.url = "assets/nowhere/pack.tar.xz"
        }
        if [.otherBytes, .notInTheLibrary].contains(trouble) { try rig.offer(new) }
        let before = rig.everything
        await #expect(throws: LanguagePackError.self) { try await rig.click() }
        #expect(rig.shell.count(.types) == 0 && rig.shell.count(.reload) == 0, "\(rig.shell.diary)")
        #expect(rig.changes(since: before) == [])
    }

    @Test func thePublicInstallOfTheLibraryStaysAsItWas() async throws {
        let rig = try PackSwitchRig(installed: nil)
        defer { rig.cleanUp() }
        let first = try rig.offerNew("1.0.0"), library = try rig.library()
        #expect(try await rig.here { try await library.install(rig.pack) } == rig.installed(first))
        let next = try rig.offerNew("1.1.0"), entry = try #require(library.newest(rig.pack, in: try await library.fetchIndex()))
        #expect(try await rig.here { try await library.install(entry, pack: rig.pack, replacing: rig.installed(first)) } == rig.installed(next))
        #expect(rig.look == "live 1.1.0" && rig.holds(next.files) && rig.names == ["zh-pinyin"], "\(rig.names)")
        try rig.store.remove(rig.pack)
        await #expect(throws: LanguagePackError.removed(rig.pack.id)) {
            try await rig.here { try await library.install(entry, pack: rig.pack, replacing: rig.installed(first)) }
        }
        #expect(rig.names == [], "\(rig.names)")
    }
}

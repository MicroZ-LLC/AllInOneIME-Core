import Foundation
import Testing
@testable import AllInOneIMECore

@Suite("A pack is switched when the app says so: the trial and what is left of it", .serialized)
struct PackSwitchTrialAcceptanceTests {
    typealias Caller = PackSwitchRig.Caller

    struct Answers: Sendable, CustomTestStringConvertible {
        let before: Bool, after: Bool
        var keepsTheNewOne: Bool { after || !before }
        var testDescription: String { "the old one \(before ? "types" : "doesn't"), the new one \(after ? "types" : "doesn't")" }
    }

    static let answers = [Answers(before: true, after: true), Answers(before: true, after: false),
                          Answers(before: false, after: true), Answers(before: false, after: false)]

    @Test(arguments: Caller.allCases, answers)
    func theOldPackComesBackOnlyIfItTypedAndTheNewOneDoesNot(caller: Caller, answers: Answers) async throws {
        let rig = try PackSwitchRig()
        defer { rig.cleanUp() }
        let new = try rig.offerNew("1.1.0")
        rig.shell.answers(answers.before, answers.after)
        #expect(try await rig.update(by: caller) == answers.keepsTheNewOne)
        #expect(rig.shell.count(.types) == 2)
        #expect(rig.look == (answers.keepsTheNewOne ? "live 1.1.0" : "live 1.0.0, refused 1.1.0"))
        #expect(rig.holds(answers.keepsTheNewOne ? new.files : rig.old))
        #expect(rig.names == (answers.keepsTheNewOne ? [] : [rig.recordName]) + ["zh-pinyin"])
    }

    @Test func aBadTrialLeavesTheOldPackByteForByteAndTheRefusalOfThatVersion() async throws {
        let rig = try PackSwitchRig()
        defer { rig.cleanUp() }
        _ = try rig.offerNew("1.1.0")
        let before = rig.everything
        rig.shell.answers(true, false)
        #expect(try await rig.run(hours: 3) == .failed)
        #expect(rig.changes(since: before) == [rig.recordName])
        let record = try #require(rig.record)
        #expect(record.target == "1.1.0" && record.refused == true)
        #expect(record.failures == 1, "one bad trial is one failure")
        #expect(abs(record.failed.timeIntervalSince(rig.start + 3 * PackSwitchRig.hour)) < 60)
    }

    @Test(arguments: Caller.allCases)
    func theOldPackThatComesBackIsDeployedAgainAtTheNextStartEvenIfTheAppEndsAtOnce(caller: Caller) async throws {
        let rig = try PackSwitchRig()
        defer { rig.cleanUp() }
        _ = try rig.offerNew("1.1.0")
        let live = rig.store.folder(rig.pack), monthAgo = rig.start - 720 * PackSwitchRig.hour
        try PackSwitchRig.setChanged(live, to: monthAgo)
        let newPackDeployed = Locked(initialState: Date.distantFuture), deployedAgain = Locked<Bool?>(initialState: nil)
        rig.shell.answers(true, false)
        rig.shell.on(.types, 1) {
            let date = try PackSwitchRig.changed(live)
            #expect(abs(date.timeIntervalSince(monthAgo)) < 1, "before the trial its date stays")
        }
        rig.shell.on(.types, 2) { newPackDeployed.withLock { $0 = Date() } }
        rig.shell.on(.reload, 2) {
            let again = try PackSwitchRig.isDeployedAgain(live, after: newPackDeployed.withLock { $0 })
            deployedAgain.withLock { $0 = again }
        }
        #expect(try await rig.update(by: caller) == false)
        #expect(rig.look == "live 1.0.0, refused 1.1.0")
        #expect(deployedAgain.withLock { $0 } == true, "the folder is newer than the deployment of the new pack when the app is told")
    }

    @Test func aRefusedVersionIsNotTriedAgainByItselfHoweverMuchTimePasses() async throws {
        let rig = try PackSwitchRig()
        defer { rig.cleanUp() }
        try await rig.refuse("1.1.0")
        let before = rig.everything
        for hours in [7, 24, 8_760] as [Double] { #expect(try await rig.run(hours: hours) == .upToDate) }
        #expect(rig.shell.diary == ["index", "index", "index"])
        #expect(rig.changes(since: before) == [])
    }

    @Test(arguments: [true, false])
    func aHigherVersionThanTheRefusedOneIsTriedInItsTurn(itTypes: Bool) async throws {
        let rig = try PackSwitchRig()
        defer { rig.cleanUp() }
        let bad = try await rig.refuse("1.1.0"), higher = try rig.publish("1.2.0")
        try rig.offer(bad, higher)
        rig.shell.answers(true, itTypes)
        #expect(try await rig.run(hours: 7) == (itTypes ? .installed(rig.installed(higher)) : .failed))
        #expect(rig.shell.diary.contains("archive 1.2.0") && !rig.shell.diary.contains("archive 1.1.0"), "\(rig.shell.diary)")
        #expect(rig.look == (itTypes ? "live 1.2.0" : "live 1.0.0, refused 1.2.0"))
        #expect(rig.holds(itTypes ? higher.files : rig.old))
    }

    @Test func theSettingsOfferTheDownloadFromTheFirstRefusalUntilAVersionIsIn() async throws {
        let rig = try PackSwitchRig()
        defer { rig.cleanUp() }
        func shown() -> Doctor.Facts.Pack { .of(rig.pack, in: rig.store, for: .fresh) }
        #expect(!rig.store.autoUpdateKeepsFailing(rig.pack) && shown() == .installed)
        try rig.keep(target: "1.1.0", failures: 1)
        #expect(!rig.store.autoUpdateKeepsFailing(rig.pack) && shown() == .installed, "one failed download isn't shown")
        try await rig.refuse("1.1.0")
        #expect(rig.store.autoUpdateKeepsFailing(rig.pack) && shown() == .outdated)
        #expect(try await rig.update(by: .click))
        #expect(!rig.store.autoUpdateKeepsFailing(rig.pack) && shown() == .installed)
        try rig.keep(target: "1.1.0", refused: true)
        #expect(!rig.store.autoUpdateKeepsFailing(rig.pack) && shown() == .installed, "a refusal of the installed version isn't shown")
    }

    private func nothingChangedWithoutTheRecord(_ rig: PackSwitchRig, _ caller: Caller) async throws {
        #expect(try await rig.update(by: caller) == false)
        #expect(rig.shell.count(.types) == 1 && rig.shell.count(.swap) == 0 && rig.shell.count(.reload) == 0, "\(rig.shell.diary)")
        #expect(rig.holds(rig.old) && !rig.hasSpare)
    }

    @Test(arguments: Caller.allCases)
    func aRefusalWhoseNameIsTakenByAFolderChangesNothing(caller: Caller) async throws {
        let rig = try PackSwitchRig()
        defer { rig.cleanUp() }
        _ = try rig.offerNew("1.1.0")
        try PackSwitchRig.write(["\(rig.recordName)/in-the-way": ""], to: rig.store.directory)
        let before = rig.everything
        try await nothingChangedWithoutTheRecord(rig, caller)
        #expect(rig.changes(since: before) == [])
    }

    @Test(.enabled(if: Available.permissionsApply, "root writes wherever it likes"), arguments: Caller.allCases)
    func aFolderThatCannotBeWrittenChangesNothing(caller: Caller) async throws {
        let rig = try PackSwitchRig()
        defer { rig.cleanUp() }
        let new = try rig.offerNew("1.1.0"), folder = rig.store.directory.path
        rig.shell.on(.types) { try FileManager.default.setAttributes([.posixPermissions: 0o500], ofItemAtPath: folder) }
        try await nothingChangedWithoutTheRecord(rig, caller)
        #expect(rig.record == nil)
        try FileManager.default.setAttributes([.posixPermissions: 0o755], ofItemAtPath: folder)
        rig.shell.startAgain()
        #expect(try await rig.run(hours: 7) == .installed(rig.installed(new)), "once it can be written, the version is taken")
    }

    @Test(arguments: Caller.allCases)
    func aSwapTheSystemRefusesLeavesTheOldPackAndIsNoRefusal(caller: Caller) async throws {
        let rig = try PackSwitchRig()
        defer { rig.cleanUp() }
        let new = try rig.offerNew("1.1.0")
        rig.shell.on(.swap) { throw CocoaError(.fileWriteUnknown) }
        #expect(try await rig.update(by: caller) == false)
        #expect(rig.shell.count(.types) == 1 && rig.shell.count(.reload) == 0, "nothing changed, so nothing is loaded: \(rig.shell.diary)")
        #expect(rig.holds(rig.old) && !rig.hasSpare && !rig.names.contains { $0.contains(".tmp-") }, "\(rig.names)")
        #expect(rig.record?.refused != true, "the version was never tried")
        rig.shell.startAgain()
        #expect(try await rig.run(hours: 7) == .installed(rig.installed(new)))
    }

    @Test(arguments: Caller.allCases)
    func aWayBackTheSystemRefusesKeepsTheOldPackForTheNextStart(caller: Caller) async throws {
        let rig = try PackSwitchRig()
        defer { rig.cleanUp() }
        _ = try rig.offerNew("1.1.0")
        rig.shell.answers(true, false)
        rig.shell.on(.swap, 2) { throw CocoaError(.fileWriteUnknown) }
        #expect(try await rig.update(by: caller) == false)
        #expect(rig.look == "live 1.1.0, spare 1.0.0, refused 1.1.0")
        #expect(rig.store.settle(rig.pack))
        #expect(rig.look == "live 1.0.0, refused 1.1.0" && rig.holds(rig.old))
    }

    @Test func aSpareLeftFromBeforeIsNotMistakenForTheWayBack() async throws {
        let rig = try PackSwitchRig()
        defer { rig.cleanUp() }
        _ = try rig.offerNew("1.1.0")
        try PackSwitchRig.write(["left-over.txt": "from an earlier switch"], to: PackSwitchRig.spare(rig.pack, in: rig.store))
        rig.shell.answers(true, false)
        #expect(try await rig.run() == .failed)
        #expect(rig.look == "live 1.0.0, refused 1.1.0" && rig.holds(rig.old))
        #expect(rig.names == [rig.recordName, "zh-pinyin"])
    }
}

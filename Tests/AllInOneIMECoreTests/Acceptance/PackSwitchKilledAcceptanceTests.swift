import AllInOneIMETestSupport
import Foundation
import Testing
@testable import AllInOneIMECore

@Suite("A pack is switched when the app says so: the app is killed during the switch", .serialized)
struct PackSwitchKilledAcceptanceTests {
    struct Kill: Sendable, CustomTestStringConvertible {
        let step: String
        var itTypes = true
        let movesBack: Bool
        var isRefused = true
        var testDescription: String { "at \(step)" + (itTypes ? "" : ", the new pack doesn't type") }
    }

    static let kills = [
        Kill(step: "types 1.0.0", movesBack: false, isRefused: false),
        Kill(step: "swap", movesBack: false),
        Kill(step: "swapped", movesBack: true),
        Kill(step: "reload 1.1.0", movesBack: true),
        Kill(step: "types 1.1.0", movesBack: true),
        Kill(step: "swap", itTypes: false, movesBack: true),
        Kill(step: "swapped", itTypes: false, movesBack: false),
        Kill(step: "reload 1.0.0", itTypes: false, movesBack: false),
    ]

    private func isSettled(_ rig: PackSwitchRig, _ store: LanguagePackStore, holds files: [String: String], look: String) {
        #expect(PackSwitchRig.look(rig.pack, in: store) == look)
        #expect(rig.holds(files, in: store), "the pack is whole")
        let settled = PackSwitchRig.everything(store.directory)
        #expect(!store.settle(rig.pack) && PackSwitchRig.everything(store.directory) == settled, "the second settle does nothing")
    }

    @Test(arguments: PackSwitchRig.Caller.allCases, kills)
    func theNextStartHasTheOldPackWholeAndDoesNotTryThatVersionAgain(caller: PackSwitchRig.Caller, kill: Kill) async throws {
        let rig = try PackSwitchRig()
        defer { rig.cleanUp() }
        let new = try rig.offerNew("1.1.0")
        rig.shell.answers(true, kill.itTypes)
        let store = try await rig.cutOff(at: kill.step, by: caller)
        #expect(store.settle(rig.pack) == kill.movesBack)
        isSettled(rig, store, holds: rig.old, look: kill.isRefused ? "live 1.0.0, refused 1.1.0" : "live 1.0.0")
        store.clearLeftovers(olderThan: 0)
        #expect(PackSwitchRig.names(store) == (kill.isRefused ? [rig.recordName] : []) + ["zh-pinyin"])

        rig.shell.startAgain()
        #expect(try await rig.run(hours: 7, in: store) == (kill.isRefused ? .upToDate : .installed(rig.installed(new))))
        #expect(rig.shell.count(.archive) == (kill.isRefused ? 0 : 1), "\(rig.shell.diary)")
        #expect(store.autoUpdateKeepsFailing(rig.pack) == kill.isRefused, "Settings offers the download")
    }

    @Test(arguments: ["swap", "types 1.1.0"], PackSwitchRig.Caller.allCases)
    func afterAKillAClickOrAHigherVersionGoesThroughTheSwitchAgain(step: String, caller: PackSwitchRig.Caller) async throws {
        let rig = try PackSwitchRig()
        defer { rig.cleanUp() }
        let new = try rig.offerNew("1.1.0"), store = try await rig.cutOff(at: step)
        store.settle(rig.pack)
        rig.shell.startAgain()
        let next = caller == .click ? new : try rig.offerNew("1.2.0")
        if caller == .click {
            #expect(try await rig.click(in: store) == rig.installed(next))
        } else {
            #expect(try await rig.run(hours: 7, in: store) == .installed(rig.installed(next)))
        }
        #expect(rig.shell.count(.types) == 2 && rig.shell.count(.swap) == 1, "\(rig.shell.diary)")
        isSettled(rig, store, holds: next.files, look: "live \(next.version)")
    }

    @Test(arguments: [("swap", "1.0.0"), ("swapped", "1.1.0"), ("reload 1.1.0", "1.1.0")])
    func withoutATrialAKillLeavesOneWholePackAndNothingToSettle(step: String, live: String) async throws {
        let rig = try PackSwitchRig()
        defer { rig.cleanUp() }
        let new = try rig.offerNew("1.1.0"), store = try await rig.cutOff(at: step, app: rig.shell.app(trial: false))
        #expect(!store.settle(rig.pack))
        isSettled(rig, store, holds: live == new.version ? new.files : rig.old, look: "live \(live)")
        store.clearLeftovers(olderThan: 0)
        #expect(PackSwitchRig.names(store) == ["zh-pinyin"])
    }

    enum Between: String, Sendable, CaseIterable, CustomTestStringConvertible {
        case theRecordIsWrittenAndTheNewPackIsNotTheSpareYet
        case theTrialWasGoodAndOnlyTheRecordIsGone
        case theTrialWasGoodAndTheOldPackIsOnItsWayOut
        case theTrialWasGoodAndTheOldPackIsHalfDeleted
        case theTrialWasBadAndTheNewPackIsHalfDeleted

        var testDescription: String { rawValue }
        var step: String {
            switch self {
            case .theRecordIsWrittenAndTheNewPackIsNotTheSpareYet: return "swap"
            case .theTrialWasBadAndTheNewPackIsHalfDeleted: return "reload 1.0.0"
            default: return "types 1.1.0"
            }
        }
        var itTyped: Bool { step == "types 1.1.0" }
    }

    @Test(arguments: Between.allCases)
    func aKillBetweenTwoStepsLeavesTheRightPackWhole(_ between: Between) async throws {
        let rig = try PackSwitchRig()
        defer { rig.cleanUp() }
        let new = try rig.offerNew("1.1.0"), files = FileManager.default
        rig.shell.answers(true, between != .theTrialWasBadAndTheNewPackIsHalfDeleted)
        let store = try await rig.cutOff(at: between.step)
        let out = store.directory.appendingPathComponent(".zh-pinyin.tmp-\(UUID().uuidString)", isDirectory: true)
        if between.itTyped { try files.removeItem(at: store.directory.appendingPathComponent(rig.recordName)) }
        if between != .theTrialWasGoodAndOnlyTheRecordIsGone { try files.moveItem(at: PackSwitchRig.spare(rig.pack, in: store), to: out) }
        if between.rawValue.hasSuffix("HalfDeleted") {
            for name in ["install.json", "default.yaml", "build"] { try files.removeItem(at: out.appendingPathComponent(name)) }
        }

        #expect(!store.settle(rig.pack))
        isSettled(rig, store, holds: between.itTyped ? new.files : rig.old,
                  look: between.itTyped ? "live 1.1.0" : "live 1.0.0, refused 1.1.0")
        store.clearLeftovers(olderThan: 0)
        #expect(PackSwitchRig.names(store) == (between.itTyped ? [] : [rig.recordName]) + ["zh-pinyin"])
    }

    @Test(.enabled(if: Available.permissionsApply, "root deletes whatever it likes"), arguments: [true, false])
    func aPackThatCanBeDeletedOnlyByHalfIsNoSpareAnyMoreAndNeverComesBack(itTypes: Bool) async throws {
        let rig = try PackSwitchRig()
        defer { rig.cleanUp() }
        let stuck = rig.store.folder(rig.pack).appendingPathComponent("stuck", isDirectory: true)
        let new = try rig.publish("1.1.0", adding: itTypes ? [:] : ["stuck/file.txt": "x"])
        if itTypes { try PackSwitchRig.write(["file.txt": "x"], to: stuck) }
        try rig.offer(new)
        rig.shell.answers(true, itTypes)
        rig.shell.on(.types, itTypes ? 1 : 2) { try FileManager.default.setAttributes([.posixPermissions: 0o500], ofItemAtPath: stuck.path) }
        #expect(try await rig.update(by: .silentUpdate) == itTypes)
        #expect(!rig.hasSpare && rig.names.contains { $0.hasPrefix(".zh-pinyin.tmp-") }, "\(rig.names)")
        isSettled(rig, rig.store, holds: itTypes ? new.files : rig.old, look: itTypes ? "live 1.1.0" : "live 1.0.0, refused 1.1.0")
    }

    @Test func aKillDuringTheWayBackAtTheStartIsSettledAtTheOneAfter() async throws {
        let rig = try PackSwitchRig(), files = FileManager.default
        defer { rig.cleanUp() }
        _ = try rig.offerNew("1.1.0")
        let killed = try await rig.cutOff(at: "types 1.1.0")
        try files.removeItem(at: rig.store.directory)
        try files.moveItem(at: killed.directory, to: rig.store.directory)

        let copies = rig.copies()
        #expect(await rig.here { rig.store.settle(rig.pack) })
        isSettled(rig, rig.store, holds: rig.old, look: "live 1.0.0, refused 1.1.0")
        #expect(copies.withLock { $0.map { $0.step } } == ["swap", "swapped"])
        for (step, store) in copies.withLock({ $0 }) {
            #expect(store.settle(rig.pack) == (step == "swap"), "killed again at \(step)")
            isSettled(rig, store, holds: rig.old, look: "live 1.0.0, refused 1.1.0")
        }
    }

    @Test func aWayBackTheSystemRefusesAtTheStartIsTriedAgainAtTheOneAfter() async throws {
        let rig = try PackSwitchRig()
        defer { rig.cleanUp() }
        _ = try rig.offerNew("1.1.0")
        let store = try await rig.cutOff(at: "types 1.1.0")
        rig.shell.startAgain()
        rig.shell.on(.swap) { throw CocoaError(.fileWriteUnknown) }
        #expect(await rig.here { store.settle(rig.pack) } == false)
        #expect(PackSwitchRig.look(rig.pack, in: store) == "live 1.1.0, spare 1.0.0, refused 1.1.0", "the old pack is still there")
        #expect(store.settle(rig.pack))
        isSettled(rig, store, holds: rig.old, look: "live 1.0.0, refused 1.1.0")
    }

    #if !os(Windows)
    @Test func aProcessReallyKilledAfterTheSwapStartsAgainWithTheOldPack() async throws {
        let note = TestScratch.temporary("killed-\(UUID().uuidString).txt")
        await #expect(processExitsWith: .signal(SIGKILL), "the update is killed while the new pack is loaded") { [path = note.path as String] in
            let rig = try PackSwitchRig()
            _ = try rig.offerNew("1.1.0")
            try Data(rig.store.directory.path.utf8).write(to: URL(fileURLWithPath: path))
            rig.shell.on(.reload) { kill(getpid(), SIGKILL) }
            try await rig.run()
        }
        let store = LanguagePackStore(directory: URL(fileURLWithPath: try String(contentsOf: note, encoding: .utf8), isDirectory: true))
        defer {
            for left in [store.directory.deletingLastPathComponent(), note] { try? FileManager.default.removeItem(at: left) }
        }
        #expect(PackSwitchRig.look(.chinesePinyin, in: store) == "live 1.1.0, spare 1.0.0, refused 1.1.0")
        #expect(store.settle(.chinesePinyin))
        #expect(PackSwitchRig.look(.chinesePinyin, in: store) == "live 1.0.0, refused 1.1.0")
        #expect(!store.settle(.chinesePinyin))
    }
    #endif
}

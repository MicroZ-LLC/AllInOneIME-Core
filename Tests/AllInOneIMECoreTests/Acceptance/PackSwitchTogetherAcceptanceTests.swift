import Foundation
import Testing
@testable import AllInOneIMECore

@Suite("A pack is switched when the app says so: two callers at once", .serialized)
struct PackSwitchTogetherAcceptanceTests {
    typealias Gate = CommandTestRunStopsTests.Gate
    typealias Click = Task<LanguagePackRecord, any Error>

    private func rigAndOther() throws -> (PackSwitchRig, PackSwitchRecorder) {
        let rig = try PackSwitchRig()
        return (rig, PackSwitchRecorder { rig.version ?? "none" })
    }

    private func app(_ rig: PackSwitchRig, duringQuiet place: Int, itWaited: Bool,
                     _ meanwhile: @escaping @Sendable () async throws -> Void) throws -> LanguagePackShell {
        var app = rig.shell.app()
        let quiet = app.untilQuiet
        app.untilQuiet = {
            _ = try await quiet()
            guard rig.shell.count(.quiet) == place else { return false }
            try await meanwhile()
            return itWaited
        }
        return app
    }

    @Test(arguments: [1, 2], [false, true])
    func whatAClickPutInMeanwhileIsNotPutInAgain(place: Int, theSilentUpdateWaited: Bool) async throws {
        let (rig, other) = try rigAndOther()
        defer { rig.cleanUp() }
        let new = try rig.offerNew("1.1.0")
        let app = try app(rig, duringQuiet: place, itWaited: theSilentUpdateWaited) {
            let clicked = try await rig.click(app: other.app())
            #expect(clicked == rig.installed(new))
        }
        #expect(try await rig.run(app: app) == .upToDate)
        #expect(other.count(.types) == 2 && other.count(.reload) == 1, "\(other.diary)")
        #expect(rig.shell.count(.types) == 0 && rig.shell.count(.reload) == 0, "one trial in all: \(rig.shell.diary)")
        #expect(rig.look == "live 1.1.0" && rig.holds(new.files) && rig.names == ["zh-pinyin"], "\(rig.names)")
    }

    @Test(arguments: [1, 2], [false, true])
    func whatAClickFoundNotToTypeMeanwhileIsNotTried(place: Int, theSilentUpdateWaited: Bool) async throws {
        let (rig, other) = try rigAndOther()
        defer { rig.cleanUp() }
        _ = try rig.offerNew("1.1.0")
        other.answers(true, false)
        let app = try app(rig, duringQuiet: place, itWaited: theSilentUpdateWaited) {
            await #expect(throws: LanguagePackError.doesNotType(rig.pack.id)) { try await rig.click(app: other.app()) }
        }
        #expect(try await rig.update(by: .silentUpdate, app: app) == false)
        #expect(other.count(.types) == 2 && rig.shell.count(.types) == 0 && rig.shell.count(.reload) == 0, "one trial in all")
        #expect(rig.look == "live 1.0.0, refused 1.1.0" && rig.holds(rig.old))
        #expect(rig.names == [rig.recordName, "zh-pinyin"], "\(rig.names)")
    }

    @Test func twoSilentUpdatesMakeOneTrial() async throws {
        let (rig, other) = try rigAndOther()
        defer { rig.cleanUp() }
        let new = try rig.offerNew("1.1.0")
        let app = try app(rig, duringQuiet: 2, itWaited: false) {
            let outcome = try await rig.run(app: other.app())
            #expect(outcome == .installed(rig.installed(new)))
        }
        #expect(try await rig.run(app: app) == .upToDate)
        #expect(other.count(.types) == 2 && rig.shell.count(.types) == 0)
        #expect(rig.look == "live 1.1.0" && rig.holds(new.files) && rig.names == ["zh-pinyin"], "\(rig.names)")
    }

    static let withTheOldPack = 1, withTheNewPack = 2

    private func app(_ rig: PackSwitchRig, whileItAsks question: Int,
                     _ meanwhile: @escaping @Sendable () async throws -> Void) throws -> LanguagePackShell {
        var app = rig.shell.app()
        let types = try #require(app.types)
        app.types = {
            let answer = await types()
            guard rig.shell.count(.types) == question else { return answer }
            do { try await meanwhile() } catch { Issue.record(error) }
            return answer
        }
        return app
    }

    private func clickUntilItIsUnpacked(_ rig: PackSwitchRig, _ other: PackSwitchRecorder) async -> Click {
        let unpacked = Gate()
        rig.shell.on(.unpacked, 2) { unpacked.open() }
        let click = Click {
            defer { unpacked.open() }
            return try await rig.click(app: other.app())
        }
        await unpacked.wait()
        await PackSwitchRig.letOthersRun { !other.diary.isEmpty }
        return click
    }

    @Test(arguments: [true, false])
    func aClickDuringASilentTrialWaitsForItsEnd(itTypes: Bool) async throws {
        let (rig, other) = try rigAndOther()
        defer { rig.cleanUp() }
        let new = try rig.offerNew("1.1.0"), click = Locked<Click?>(initialState: nil)
        rig.shell.answers(true, itTypes)
        rig.shell.on(.types, Self.withTheNewPack) { #expect(other.diary == [], "nothing is asked for the click during the trial") }
        let app = try app(rig, whileItAsks: Self.withTheOldPack) {
            let started = await clickUntilItIsUnpacked(rig, other)
            click.withLock { $0 = started }
        }
        #expect(try await rig.run(app: app) == (itTypes ? .installed(rig.installed(new)) : .failed))
        let clicked = await click.withLock { $0 }?.result
        #expect(other.diary == (itTypes ? [] : ["types 1.0.0", "reload 1.1.0", "types 1.1.0"]))
        if !itTypes { #expect(try clicked?.get() == rig.installed(new), "a click tries what the silent update refused") }
        #expect(rig.look == "live 1.1.0" && rig.holds(new.files) && rig.names == ["zh-pinyin"], "\(rig.names)")
        #expect(!rig.store.settle(rig.pack) && rig.version == "1.1.0")
    }

    private func leavesTheTrialAlone(_ rig: PackSwitchRig, _ other: PackSwitchRecorder) async {
        await PackSwitchRig.letOthersRun(turns: 50_000) { rig.shell.count(.swap) > 1 || !other.diary.isEmpty }
        #expect(rig.look == "live 1.1.0, spare 1.0.0, refused 1.1.0" && rig.shell.count(.swap) == 1 && other.diary == [], "\(other.diary)")
    }

    @Test(arguments: [true, false])
    func aClickWhileTheNewPackIsLiveOnTrialWaitsForItsEnd(itTypes: Bool) async throws {
        let (rig, other) = try rigAndOther()
        defer { rig.cleanUp() }
        let new = try rig.offerNew("1.1.0"), click = Locked<Click?>(initialState: nil)
        rig.shell.answers(true, itTypes)
        let app = try app(rig, whileItAsks: Self.withTheNewPack) {
            click.withLock { $0 = Click { try await rig.click(app: other.app()) } }
            await leavesTheTrialAlone(rig, other)
        }
        #expect(try await rig.update(by: .silentUpdate, app: app) == itTypes)
        let clicked = await click.withLock { $0 }?.result
        if itTypes {
            #expect(throws: LanguagePackError.noNewerVersion(rig.pack.id)) { try clicked?.get() }
        } else {
            #expect(try clicked?.get() == rig.installed(new), "a click tries what the silent update refused")
        }
        #expect(rig.look == "live 1.1.0" && rig.holds(new.files) && rig.names == ["zh-pinyin"], "\(rig.names)")
        #expect(!rig.store.settle(rig.pack))
    }

    @Test(arguments: [true, false])
    func aSilentUpdateWhileTheNewPackOfAClickIsLiveOnTrialWaitsForItsEnd(itTypes: Bool) async throws {
        let (rig, other) = try rigAndOther()
        defer { rig.cleanUp() }
        let new = try rig.offerNew("1.1.0"), silent = Locked<Task<LanguagePackAutoUpdate.Outcome, any Error>?>(initialState: nil)
        rig.shell.answers(true, itTypes)
        let app = try app(rig, whileItAsks: Self.withTheNewPack) {
            silent.withLock { $0 = Task { try await rig.run(hours: 7, app: other.app()) } }
            await leavesTheTrialAlone(rig, other)
        }
        #expect(try await rig.update(by: .click, app: app) == itTypes)
        #expect(try await silent.withLock { $0 }?.value == .upToDate)
        #expect(rig.shell.count(.swap) == (itTypes ? 1 : 2) && other.diary == [], "one trial, one way back: \(rig.shell.diary), \(other.diary)")
        #expect(rig.look == (itTypes ? "live 1.1.0" : "live 1.0.0, refused 1.1.0") && rig.holds(itTypes ? new.files : rig.old))
    }

    @Test(arguments: [true, false])
    func aWayBackThatFailedInAClickIsMadeByTheReadySilentUpdateBeforeItsTrial(itTypes: Bool) async throws {
        let (rig, other) = try rigAndOther()
        defer { rig.cleanUp() }
        let new = try rig.offerNew("1.2.0"), bad = try rig.publish("1.1.0"), diary = Locked<[String]>(initialState: [])
        rig.shell.types(only: ["1.0.0"] + (itTypes ? ["1.2.0"] : []))
        other.types(only: "1.0.0")
        rig.shell.on(.swap, 2) { throw CocoaError(.fileWriteUnknown) }
        let app = try app(rig, duringQuiet: 2, itWaited: false) {
            try rig.offer(bad)
            await #expect(throws: LanguagePackError.doesNotType(rig.pack.id)) { try await rig.click(app: other.app()) }
            #expect(rig.look == "live 1.1.0, spare 1.0.0, refused 1.1.0", "the control")
            diary.withLock { $0 = rig.shell.diary }
        }
        #expect(try await rig.run(app: app) == (itTypes ? .installed(rig.installed(new)) : .failed))
        #expect(Array(rig.shell.diary.dropFirst(diary.withLock { $0.count })) == Self.wayBackThenTrial(typing: itTypes))
        #expect(rig.look == (itTypes ? "live 1.2.0" : "live 1.0.0, refused 1.2.0") && rig.holds(itTypes ? new.files : rig.old))
    }

    @Test(arguments: [true, false])
    func aWayBackThatFailedInTheSilentUpdateIsMadeByTheReadyClickBeforeItsTrial(itTypes: Bool) async throws {
        let (rig, other) = try rigAndOther()
        defer { rig.cleanUp() }
        _ = try rig.offerNew("1.1.0")
        let new = try rig.publish("1.2.0"), click = Locked<Click?>(initialState: nil)
        rig.shell.types(only: "1.0.0")
        other.types(only: ["1.0.0"] + (itTypes ? ["1.2.0"] : []))
        rig.shell.on(.swap, 2) { throw CocoaError(.fileWriteUnknown) }
        let app = try app(rig, whileItAsks: Self.withTheOldPack) {
            try rig.offer(new)
            let started = await clickUntilItIsUnpacked(rig, other)
            click.withLock { $0 = started }
        }
        #expect(try await rig.run(app: app) == .failed)
        let clicked = await click.withLock { $0 }?.result
        #expect((try? clicked?.get()) == (itTypes ? rig.installed(new) : nil))
        #expect(other.diary == Self.wayBackThenTrial(typing: itTypes).filter { $0 != "swap" })
        #expect(rig.look == (itTypes ? "live 1.2.0" : "live 1.0.0, refused 1.2.0") && rig.holds(itTypes ? new.files : rig.old))
    }

    private static func wayBackThenTrial(typing itTypes: Bool) -> [String] {
        ["swap", "reload 1.0.0", "types 1.0.0", "swap", "reload 1.2.0", "types 1.2.0"] + (itTypes ? [] : ["swap", "reload 1.0.0"])
    }

    @Test func aPackRemovedAndDownloadedAgainDuringATrialIsKept() async throws {
        let (rig, other) = try rigAndOther()
        defer { rig.cleanUp() }
        let new = try rig.offerNew("1.1.0"), click = Locked<Click?>(initialState: nil)
        rig.shell.answers(true, false)
        let app = try app(rig, whileItAsks: Self.withTheNewPack) {
            try rig.store.remove(rig.pack)
            let started = await clickUntilItIsUnpacked(rig, other)
            click.withLock { $0 = started }
        }
        #expect(try await rig.run(app: app) == .notInstalled)
        #expect(try await click.withLock { $0 }?.value == rig.installed(new))
        #expect(other.diary == ["reload 1.1.0"], "a first install has no trial")
        #expect(rig.look == "live 1.1.0" && rig.holds(new.files) && rig.names == ["zh-pinyin"], "\(rig.names)")
        #expect(!rig.store.settle(rig.pack) && rig.version == "1.1.0")
    }

    private func clickThatIsRefused(_ rig: PackSwitchRig, _ other: PackSwitchRecorder, onTrial: Gate,
                                    after lastQuestion: @escaping @Sendable () async -> Void) throws -> @Sendable () -> Click {
        var app = other.app()
        let types = try #require(app.types)
        app.types = {
            _ = await types()
            guard other.count(.types) == Self.withTheNewPack else { return true }
            onTrial.open()
            await lastQuestion()
            return false
        }
        return { [app] in
            Click {
                defer { onTrial.open() }
                return try await rig.click(app: app)
            }
        }
    }

    @Test func theSilentUpdateReadyDuringAClicksTrialDoesNotTryWhatThatOneRefuses() async throws {
        let (rig, other) = try rigAndOther()
        defer { rig.cleanUp() }
        _ = try rig.offerNew("1.1.0")
        let onTrial = Gate(), click = Locked<Click?>(initialState: nil)
        let begin = try clickThatIsRefused(rig, other, onTrial: onTrial) {
            await PackSwitchRig.letOthersRun { rig.shell.count(.types) > 0 }
        }
        let app = try app(rig, duringQuiet: 2, itWaited: false) {
            click.withLock { $0 = begin() }
            await onTrial.wait()
        }
        #expect(try await rig.update(by: .silentUpdate, app: app) == false)
        let clicked = await click.withLock { $0 }?.result
        #expect(throws: LanguagePackError.doesNotType(rig.pack.id)) { try clicked?.get() }
        #expect(rig.shell.count(.types) == 0 && rig.shell.count(.reload) == 0, "one trial in all: \(rig.shell.diary)")
        #expect(rig.look == "live 1.0.0, refused 1.1.0" && rig.holds(rig.old))
        #expect(rig.names == [rig.recordName, "zh-pinyin"], "\(rig.names)")
    }

    @Test func aDownloadThatFailsAfterAClicksBadTrialLeavesTheRefusal() async throws {
        let (rig, other) = try rigAndOther()
        defer { rig.cleanUp() }
        let new = try rig.offerNew("1.1.0")
        other.answers(true, false)
        let app = try app(rig, duringQuiet: 1, itWaited: false) {
            await #expect(throws: LanguagePackError.doesNotType(rig.pack.id)) { try await rig.click(app: other.app()) }
            rig.breakArchive(of: new)
        }
        #expect(try await rig.update(by: .silentUpdate, app: app) == false)
        #expect(rig.look == "live 1.0.0, refused 1.1.0")
        #expect(try await rig.run(hours: 7) == .upToDate, "1.1.0 didn't type on this Mac: it isn't tried again by itself")
    }

    @Test func aDownloadThatFailsDuringAClicksTrialLeavesTheWayBack() async throws {
        let (rig, other) = try rigAndOther()
        defer { rig.cleanUp() }
        let new = try rig.offerNew("1.1.0"), onTrial = Gate(), isOver = Gate()
        let click = Locked<Click?>(initialState: nil), hasFailed = Locked(initialState: false)
        let begin = try clickThatIsRefused(rig, other, onTrial: onTrial) { await isOver.wait() }
        let app = try app(rig, duringQuiet: 1, itWaited: false) {
            click.withLock { $0 = begin() }
            await onTrial.wait()
            rig.breakArchive(of: new)
        }
        let silent = Task {
            defer {
                hasFailed.withLock { $0 = true }
                onTrial.open()
            }
            return try await rig.update(by: .silentUpdate, app: app)
        }
        await onTrial.wait()
        await PackSwitchRig.letOthersRun(turns: 50_000) { hasFailed.withLock { $0 } }
        let killed = LanguagePackStore(directory: rig.lib.root.appendingPathComponent("killed", isDirectory: true))
        let copied = Result { try FileManager.default.copyItem(at: rig.store.directory, to: killed.directory) }
        isOver.open()
        #expect(try await silent.value == false)
        _ = await click.withLock { $0 }?.result
        try copied.get()

        #expect(killed.settle(rig.pack) && rig.holds(rig.old, in: killed), "an app killed during the trial starts with the pack that types")
        #expect(PackSwitchRig.look(rig.pack, in: killed) == "live 1.0.0, refused 1.1.0")
        #expect(rig.look == "live 1.0.0, refused 1.1.0" && rig.holds(rig.old))
    }

    @Test func anIndexThatCannotBeReadAfterAClicksBadTrialLeavesTheRefusal() async throws {
        let (rig, other) = try rigAndOther()
        defer { rig.cleanUp() }
        _ = try rig.offerNew("1.1.0")
        let isAsked = Gate(), isAnswered = Gate()
        rig.shell.on(.index) { isAsked.open() }
        PackSwitchServer.holdTheNextAnswer(of: rig.lib.base + LanguagePackLibrary.indexName, until: isAnswered)
        let silent = Task {
            defer { isAsked.open() }
            return try await rig.update(by: .silentUpdate)
        }
        await isAsked.wait()
        other.answers(true, false)
        await #expect(throws: LanguagePackError.doesNotType(rig.pack.id)) { try await rig.click(app: other.app()) }
        rig.breakIndex()
        isAnswered.open()
        #expect(try await silent.value == false)
        #expect(rig.look == "live 1.0.0, refused 1.1.0")
    }

    @Test(arguments: [withTheOldPack, withTheNewPack], [true, false])
    func aVersionPutInFromOutsideDuringATrialIsKept(question: Int, itTypes: Bool) async throws {
        for caller in PackSwitchRig.Caller.allCases {
            let rig = try PackSwitchRig()
            defer { rig.cleanUp() }
            _ = try rig.offerNew("1.1.0")
            let outside = try PackSwitchRig.files(rig.pack, "1.2.0")
            rig.shell.answers(true, itTypes)
            rig.shell.on(.types, question) { try rig.putInstalled(outside, version: "1.2.0") }
            #expect(try await rig.update(by: caller) == false)
            #expect(rig.look == "live 1.2.0" && rig.holds(outside) && rig.names == ["zh-pinyin"], "\(rig.look), \(rig.names)")
            #expect(!rig.store.settle(rig.pack) && rig.version == "1.2.0")
        }
    }

    struct Removal: Sendable, CustomTestStringConvertible {
        let call: PackSwitchCall, nth: Int, itTypes: Bool
        var testDescription: String { "at \(call.rawValue) \(nth)" + (itTypes ? "" : ", the new pack doesn't type") }
    }

    static let during: [(PackSwitchCall, Int)] = [(.types, 1), (.swap, 1), (.swapped, 1), (.reload, 1), (.types, 2)]
    static let removals = during.flatMap { call, nth in [true, false].map { Removal(call: call, nth: nth, itTypes: $0) } }
    static let onTheWayBack = [PackSwitchCall.swap, .swapped, .reload].map { Removal(call: $0, nth: 2, itTypes: false) }

    @Test(arguments: removals)
    func aPackRemovedDuringASilentTrialStaysRemovedAndNothingIsLeft(_ removal: Removal) async throws {
        let (rig, _) = try rigAndOther()
        defer { rig.cleanUp() }
        _ = try rig.offerNew("1.1.0")
        try rig.keep(target: "1.1.0", failures: 2)
        rig.shell.answers(true, removal.itTypes)
        rig.shell.on(removal.call, removal.nth) { try rig.store.remove(rig.pack) }
        #expect(try await rig.run() == .notInstalled)
        #expect(rig.names == [], "\(rig.names)")
        #expect(!rig.store.settle(rig.pack) && rig.version == nil)
    }

    @Test(arguments: removals)
    func aClickWhosePackIsRemovedDuringTheTrialSaysSo(_ removal: Removal) async throws {
        let (rig, _) = try rigAndOther()
        defer { rig.cleanUp() }
        _ = try rig.offerNew("1.1.0")
        rig.shell.answers(true, removal.itTypes)
        rig.shell.on(removal.call, removal.nth) { try rig.store.remove(rig.pack) }
        await #expect(throws: LanguagePackError.removed(rig.pack.id)) { try await rig.click() }
        #expect(rig.names == [], "\(rig.names)")
    }

    @Test(arguments: PackSwitchRig.Caller.allCases, onTheWayBack)
    func aPackRemovedOnTheWayBackStaysRemovedAlsoAfterTheNextStart(caller: PackSwitchRig.Caller, removal: Removal) async throws {
        let (rig, _) = try rigAndOther()
        defer { rig.cleanUp() }
        _ = try rig.offerNew("1.1.0")
        rig.shell.answers(true, false)
        rig.shell.on(removal.call, removal.nth) { try rig.store.remove(rig.pack) }
        #expect(try await rig.update(by: caller) == false)
        #expect(rig.version == nil)
        #expect(!rig.store.settle(rig.pack))
        #expect(rig.version == nil && rig.names == [], "\(rig.names)")
    }
}

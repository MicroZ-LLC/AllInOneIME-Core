import Foundation
import Testing
@testable import AllInOneIMECore

@Suite("A pack is switched when the app says so: room on the disk", .serialized)
struct PackSwitchRoomAcceptanceTests {
    typealias Caller = PackSwitchRig.Caller

    static let sizes: [Int?] = [100, 700_000_000, nil]

    private static func roomForTheDownload(_ new: PackSwitchRig.Offer) -> Int64 {
        Int64(new.installedSize.map { new.size + 2 * $0 } ?? 4 * new.size)
    }

    private static func isOutOfSpace(_ error: any Error) -> Bool {
        (error as? CocoaError)?.code == .fileWriteOutOfSpace || (error as? POSIXError)?.code == .ENOSPC
    }

    private func hasNoRoom(_ rig: PackSwitchRig, _ caller: Caller, downloads: Int) async throws {
        let before = rig.everything
        if caller == .click {
            let error = await #expect(throws: (any Error).self) { try await rig.click() }
            #expect(error.map(Self.isOutOfSpace) == true, "a click says that the disk is full: \(String(describing: error))")
        } else {
            #expect(try await rig.update(by: caller) == false)
        }
        #expect(rig.shell.count(.archive) == downloads && rig.shell.count(.types) == 0, "\(rig.shell.diary)")
        #expect(rig.shell.count(.swap) == 0 && rig.shell.count(.reload) == 0, "\(rig.shell.diary)")
        #expect(rig.changes(since: before) == [], "nothing is kept, counted or left behind")
    }

    @Test(arguments: Caller.allCases, sizes)
    func oneByteTooFewBeforeTheDownloadStopsItThereAndThatByteLetsItGo(caller: Caller, installedSize: Int?) async throws {
        let rig = try PackSwitchRig()
        defer { rig.cleanUp() }
        let new = try rig.publish("1.1.0", installedSize: installedSize), room = Self.roomForTheDownload(new)
        try rig.offer(new)
        rig.shell.free { room - 1 }
        try await hasNoRoom(rig, caller, downloads: 0)
        rig.shell.startAgain()
        rig.shell.free { rig.shell.count(.archive) == 0 ? room : .max }
        #expect(try await rig.update(by: caller))
        #expect(rig.look == "live 1.1.0" && rig.holds(new.files))
    }

    @Test(arguments: Caller.allCases)
    func oneByteTooFewBeforeTheSwitchStopsItThereAndThatByteLetsItGo(caller: Caller) async throws {
        let rig = try PackSwitchRig()
        defer { rig.cleanUp() }
        let new = try rig.publish("1.1.0", installedSize: 5_000)
        try rig.offer(new)
        rig.shell.free { rig.shell.count(.unpacked) == 0 ? .max : 4_999 }
        try await hasNoRoom(rig, caller, downloads: 1)
        rig.shell.startAgain()
        rig.shell.free { rig.shell.count(.unpacked) == 0 ? .max : 5_000 }
        #expect(try await rig.update(by: caller))
        #expect(rig.look == "live 1.1.0" && rig.holds(new.files))
    }

    @Test(arguments: Caller.allCases)
    func noRoomLeavesAnEarlierRecordAsItWas(caller: Caller) async throws {
        let rig = try PackSwitchRig()
        defer { rig.cleanUp() }
        let bad = try await rig.refuse("1.1.0"), next = try rig.publish("1.2.0")
        try rig.offer(bad, next)
        try rig.keep(target: "1.1.0", refused: true)
        rig.shell.free { 0 }
        try await hasNoRoom(rig, caller, downloads: 0)
        #expect(rig.look == "live 1.0.0, refused 1.1.0")
    }

    @Test func aFullDiskIsNeverCountedAsAFailureHoweverOftenItIsSeen() async throws {
        let rig = try PackSwitchRig()
        defer { rig.cleanUp() }
        let new = try rig.offerNew("1.1.0")
        rig.shell.free { 0 }
        for hours in [0.0, 0.1, 7, 14, 21] { try await rig.run(hours: hours) }
        #expect(rig.record == nil && !rig.store.autoUpdateKeepsFailing(rig.pack) && rig.shell.count(.index) == 5)
        rig.shell.free { nil }
        #expect(try await rig.run(hours: 21.1) == .installed(rig.installed(new)), "it isn't held back once there is room")
    }

    @Test func aFirstInstallAsksForTheRoomOfAFolderThatIsThere() async throws {
        let rig = try PackSwitchRig(installed: nil)
        defer { rig.cleanUp() }
        let new = try rig.offerNew("1.1.0"), room = Self.roomForTheDownload(new)
        #expect(!FileManager.default.fileExists(atPath: rig.store.directory.path), "the control: no pack was ever here")
        rig.shell.free { room - 1 }
        let error = await #expect(throws: (any Error).self) { try await rig.click() }
        #expect(error.map(Self.isOutOfSpace) == true, "\(String(describing: error))")
        #expect(rig.shell.count(.archive) == 0 && rig.names == [], "\(rig.names)")
        rig.shell.free { room }
        #expect(try await rig.click() == rig.installed(new))
        let asked = rig.shell.roomWasAskedOfFoldersThatExist
        #expect(asked.count >= 3 && asked.allSatisfy { $0 }, "a folder that isn't there has no free space to tell: \(asked)")
    }
}

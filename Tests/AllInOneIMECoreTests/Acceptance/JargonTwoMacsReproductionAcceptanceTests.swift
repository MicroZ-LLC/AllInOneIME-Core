import AllInOneIMETestSupport
import Foundation
import Testing
@testable import AllInOneIMECore

@Suite
struct JargonTwoMacsReproductionAcceptanceTests {
    final class TwoMacs {
        let root = TestScratch.temporary("aio-jargon-two-macs-\(UUID().uuidString)")
        let drive: URL
        private var minute = 0.0

        init() throws {
            drive = root.appendingPathComponent("drive")
            try FileManager.default.createDirectory(at: drive, withIntermediateDirectories: true)
        }

        deinit { try? FileManager.default.removeItem(at: root) }

        func file(_ mac: String) -> URL { root.appendingPathComponent(mac + "/jargon.txt") }

        func setUp(_ mac: String) throws {
            try FileManager.default.createDirectory(at: root.appendingPathComponent(mac), withIntermediateDirectories: true)
            var config = Config.default
            config.iCloudSync.enabled = true
            config.jargonFile = file(mac).path
            try config.write(to: root.appendingPathComponent(mac + "/config.json"))
        }

        func save(_ text: String, on mac: String) throws {
            minute += 1
            try Data(text.utf8).write(to: file(mac))
            try FileManager.default.setAttributes([.modificationDate: pt(minute)], ofItemAtPath: file(mac).path)
        }

        func sync(_ mac: String) {
            minute += 1
            let now = pt(minute), dir = root.appendingPathComponent(mac)
            let report = ICloudSyncEngine(folder: ICloudSyncFolder(url: drive.appendingPathComponent("AllInOneIME")),
                                          configURL: dir.appendingPathComponent("config.json"),
                                          stateURL: dir.appendingPathComponent("sync/state.json"),
                                          questionsURL: dir.appendingPathComponent("questions.json"),
                                          now: { now }, machineID: { "machine-" + mac }).run()
            #expect(report.outcome == .synced, "\(mac): \(report.outcome)")
        }

        func lines(_ mac: String) throws -> [String] {
            try String(contentsOf: file(mac), encoding: .utf8).split(separator: "\n").map(String.init)
        }
    }

    @Test(arguments: [["A", "B"], ["B", "A"]])
    func linesAddedOnTwoMacsBeforeEitherSawTheOthersAreOnBothMacs(_ order: [String]) throws {
        let macs = try TwoMacs()
        for mac in ["A", "B"] { try macs.setUp(mac) }
        try macs.save("shared\n", on: "A")
        for mac in ["A", "B", "A"] { macs.sync(mac) }
        try #require(try macs.lines("B") == ["shared"], "setup: B took the list")
        try macs.save("shared\nadded on A\n", on: "A")
        try macs.save("shared\nadded on B\n", on: "B")
        for mac in order + order { macs.sync(mac) }
        for mac in ["A", "B"] {
            #expect(try macs.lines(mac).sorted() == ["added on A", "added on B", "shared"], "the list on \(mac)")
        }
        #expect(try Data(contentsOf: macs.file("A")) == Data(contentsOf: macs.file("B")), "the two files differ")
    }
}

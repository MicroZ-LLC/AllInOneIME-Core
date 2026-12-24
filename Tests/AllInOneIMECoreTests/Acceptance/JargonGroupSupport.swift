import Foundation
import Testing
@testable import AllInOneIMECore

final class JargonGroup {
    let world = ProbeWorld()
    let cloud: URL
    let macs: [JargonPlayer]
    private(set) var minute = 0.0

    init(_ names: [String], older: Set<String> = []) {
        let world = world
        cloud = world.drive("cloud")
        macs = names.map { JargonPlayer($0, older: older.contains($0), clock: 0, in: world) }
        for mac in macs { mac.use(drive: cloud) }
    }

    var cloudFolder: URL { cloud.appendingPathComponent(ICloudSync.folderName) }

    subscript(_ name: String) -> JargonPlayer { macs.first { $0.name == name }! }

    func next() -> Double {
        minute += 1
        return minute
    }

    func save(_ text: String, on name: String) { self[name].save(JargonText(Data(text.utf8)), at: next()) }

    func add(_ line: String, on name: String) {
        var text = self[name].text
        text.insert(line, at: text.lines.count)
        self[name].save(text, at: next())
    }

    func change(_ line: String, to new: String, on name: String) {
        var text = self[name].text
        text.change(line, to: new)
        self[name].save(text, at: next())
    }

    func remove(_ line: String, on name: String) {
        var text = self[name].text
        text.remove(line)
        self[name].save(text, at: next())
    }

    @discardableResult
    func sync(_ name: String, during: (() -> Void)? = nil) throws -> Bool { try self[name].run(at: next(), during: during) }

    func report(_ name: String) -> ICloudSyncEngine.Report { self[name].probe.sync(at: pt(next())) }

    func goOffline(_ name: String) {
        probeCopyDrive(cloud, self[name].side.drive)
        self[name].use(drive: self[name].side.drive)
    }

    func comeBack(_ name: String, iCloudKeepsItsFiles: Bool) {
        if iCloudKeepsItsFiles { probeCopyDrive(self[name].side.drive, cloud) }
        self[name].use(drive: cloud)
    }

    func deleteICloudsFiles() { try? FileManager.default.removeItem(at: cloudFolder) }

    func iCloudHas(_ file: JargonCloudFile) -> Bool {
        FileManager.default.fileExists(atPath: cloudFolder.appendingPathComponent(file.name).path)
    }

    func start(_ text: String, first: String) throws {
        save(text, on: first)
        let order = [first] + macs.map(\.name).filter { $0 != first }
        for name in order + order { try sync(name) }
        try #require(macs.allSatisfy { $0.bytes == Data(text.utf8) }, "setup: every Mac holds the list")
    }

    func settle() throws {
        for _ in 0..<4 where try macs.map({ try sync($0.name) }).contains(true) {}
    }

    func expectAgreed(on lines: [String], butMayHold extra: Set<String> = [], sourceLocation: SourceLocation = #_sourceLocation) throws {
        for mac in macs {
            #expect(mac.text.items.filter { !extra.contains($0) }.sorted() == lines.sorted(), "\(mac.name): \(mac.text.items)", sourceLocation: sourceLocation)
            #expect(mac.bytes == macs[0].bytes, "\(mac.name) and \(macs[0].name) differ", sourceLocation: sourceLocation)
            #expect(try !sync(mac.name), "\(mac.name) isn't quiet", sourceLocation: sourceLocation)
        }
        #expect(try Data(contentsOf: cloudFolder.appendingPathComponent(ICloudSync.jargonFile)) == macs[0].bytes, "iCloud's file",
                sourceLocation: sourceLocation)
        #expect(iCloudHas(.settings), "iCloud's entry", sourceLocation: sourceLocation)
    }
}

extension JargonPlayer {
    var probe: ProbeMac {
        guard case let .newer(mac) = kind else { preconditionFailure("\(name) runs 0.7.8") }
        return mac
    }

    func use(drive: URL) {
        switch kind {
        case let .newer(mac): mac.use(drive: drive)
        case let .older(mac): mac.folder = ICloudSyncFolder(url: drive.appendingPathComponent(ICloudSync.folderName))
        }
    }
}

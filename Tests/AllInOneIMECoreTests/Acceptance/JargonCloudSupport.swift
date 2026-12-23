import AllInOneIMETestSupport
import Foundation
import Testing
@testable import AllInOneIMECore

enum JargonCloudFile: String, CaseIterable, Sendable {
    case settings, list

    var name: String { self == .settings ? ICloudSync.settingsFile : ICloudSync.jargonFile }
}

final class JargonCloud {
    private struct Version { let data: Data, number: Int, writtenAt: Double }

    private var held: [JargonCloudFile: Version] = [:]
    private var count = 0

    @discardableResult
    func exchange(_ file: JargonCloudFile, with side: JargonCloudSide) -> Bool {
        let here = try? Data(contentsOf: side.url(file)), server = held[file]
        let isNewHere = here != nil && here != side.seen[file]?.data
        let isNewThere = server != nil && server?.number != side.seen[file]?.number
        if let here, isNewHere, !isNewThere || side.writtenAt[file] ?? 0 >= server?.writtenAt ?? 0 {
            count += 1
            held[file] = Version(data: here, number: count, writtenAt: side.writtenAt[file] ?? 0)
            side.seen[file] = (here, count)
            return true
        } else if let server, isNewThere {
            try! FileManager.default.createDirectory(at: side.folder, withIntermediateDirectories: true)
            try! server.data.write(to: side.url(file), options: .atomic)
            side.seen[file] = (server.data, server.number)
            return true
        }
        return false
    }
}

final class JargonCloudSide {
    let drive: URL
    var seen: [JargonCloudFile: (data: Data, number: Int)] = [:]
    var writtenAt: [JargonCloudFile: Double] = [:]

    init(drive: URL) { self.drive = drive }

    var folder: URL { drive.appendingPathComponent("AllInOneIME") }

    func url(_ file: JargonCloudFile) -> URL { folder.appendingPathComponent(file.name) }

    func noteWrites(at minute: Double, _ run: () throws -> Void) rethrows {
        let before = JargonCloudFile.allCases.map { try? Data(contentsOf: url($0)) }
        try run()
        for (file, data) in zip(JargonCloudFile.allCases, before) where (try? Data(contentsOf: url(file))) != data { writtenAt[file] = minute }
    }
}

enum JargonCrash: String, CaseIterable, Sendable {
    case beforeAnyUpload, beforeTheListsUpload, beforeTheEntrysUpload, beforeTheCopy, beforeTheState

    var blockedUploads: [JargonCloudFile] {
        switch self {
        case .beforeAnyUpload: [.settings, .list]
        case .beforeTheListsUpload: [.list]
        case .beforeTheEntrysUpload: [.settings]
        case .beforeTheCopy, .beforeTheState: []
        }
    }
}

struct JargonFiles: FileOps {
    struct Stopped: Error {}

    var system = SystemFileOps()
    let onWrite: @Sendable (URL) throws -> Void

    func swap(_ source: URL, into destination: URL, exists: Bool) throws { try system.swap(source, into: destination, exists: exists) }
    func recoverInterruptedSwaps(in folder: URL) { system.recoverInterruptedSwaps(in: folder) }
    func writePrivate(_ data: Data, to url: URL, stagingIn staging: URL?) throws {
        try onWrite(url)
        try system.writePrivate(data, to: url, stagingIn: staging)
    }
    func modificationDate(atPath path: String) -> Date? { system.modificationDate(atPath: path) }
    func trash(_ url: URL) throws { try system.trash(url) }
    func isQuarantined(_ url: URL) -> Bool { system.isQuarantined(url) }

    static func watching<T>(_ onWrite: @escaping @Sendable (URL) throws -> Void, _ run: () -> T) -> T {
        var platform = Platform.current
        platform.files = JargonFiles(onWrite: onWrite)
        return Platform.$override.withValue(platform, operation: run)
    }
}

extension ProbeMac {
    var jargonItems: [String] {
        String(decoding: jargonBytes ?? Data(), as: UTF8.self).split(whereSeparator: \.isNewline).map {
            $0.trimmingCharacters(in: .whitespacesAndNewlines.union(CharacterSet(charactersIn: "\u{FEFF}")))
        }.filter { !$0.isEmpty }.sorted()
    }

    static func withJargonCrashes(_ name: String, in world: ProbeWorld, drive: URL) -> ProbeMac {
        ProbeMac(name, in: world, drive: drive) {
            $0.iCloudSync = ICloudSyncSettings(enabled: true, settings: false, learnedWords: false, recentQuestions: true)
        }
    }

    func syncStopped(_ crash: JargonCrash, at date: Date) -> ICloudSyncEngine.Report {
        let folder = engine.folder.url, fm = FileManager.default
        let blocked = crash.blockedUploads.map { folder.appendingPathComponent($0.name) }
        func aside(_ url: URL) -> URL { url.appendingPathExtension("aside") }
        var e = engine
        e.now = { date }
        e.afterQuestionsRead = {
            try! fm.createDirectory(at: folder, withIntermediateDirectories: true)
            for url in blocked {
                if fm.fileExists(atPath: url.path) { try! fm.moveItem(at: url, to: aside(url)) }
                try! fm.createDirectory(at: url.appendingPathComponent("full"), withIntermediateDirectories: true)
            }
        }
        let state = engine.stateURL.lastPathComponent, stopsAtCopy = crash != .beforeTheState
        let report = JargonFiles.watching({ url in
            guard url.lastPathComponent != state, !stopsAtCopy || url.lastPathComponent != "jargon-base.json" else { throw JargonFiles.Stopped() }
        }, e.run)
        for url in blocked where fm.fileExists(atPath: url.appendingPathComponent("full").path) {
            try! fm.removeItem(at: url)
            if fm.fileExists(atPath: aside(url).path) { try! fm.moveItem(at: aside(url), to: url) }
        }
        return report
    }
}

final class JargonPair {
    let world = ProbeWorld()
    let drive: URL
    let a: ProbeMac
    let b: ProbeMac
    private(set) var minute = 0.0

    init(_ start: String, _ change: (inout Config) -> Void = { _ in }) throws {
        drive = world.drive("jargon-pair")
        a = ProbeMac("pair-A", in: world, drive: drive) { $0.iCloudSync.recentQuestions = true; change(&$0) }
        b = ProbeMac("pair-B", in: world, drive: drive) { $0.iCloudSync.recentQuestions = true; change(&$0) }
        save(start, on: a)
        for mac in [a, b, a, b] { sync(mac) }
        try #require(b.jargonBytes == Data(start.utf8) && a.jargonBytes == b.jargonBytes, "setup: both Macs hold the list")
    }

    func tick() -> Date {
        minute += 1
        return pt(minute)
    }

    func save(_ text: String, on mac: ProbeMac) { mac.jargon(text, at: tick()) }

    @discardableResult
    func sync(_ mac: ProbeMac) -> ICloudSyncEngine.Report { mac.sync(at: tick()) }

    func cloudURL(_ file: JargonCloudFile) -> URL { drive.appendingPathComponent("AllInOneIME/" + file.name) }

    func cloudText() throws -> String { String(decoding: try Data(contentsOf: cloudURL(.list)), as: UTF8.self) }

    func cloudEntry() throws -> ICloudSync.Entry {
        let entries = try ICloudSync.RemoteSettings.parse(Data(contentsOf: cloudURL(.settings))).entries
        return try #require(entries[ICloudSync.jargonKey], "the list has an entry in iCloud")
    }

    func bothSave(_ onA: String, _ onB: String) {
        save(onA, on: a)
        save(onB, on: b)
    }

    func expectBoth(_ text: String, _ what: String = "", sourceLocation: SourceLocation = #_sourceLocation) {
        expectEach([a, b], text, what, sourceLocation: sourceLocation)
    }

    func expectEach(_ macs: [ProbeMac], _ text: String, _ what: String = "", sourceLocation: SourceLocation = #_sourceLocation) {
        for round in 0..<3 {
            for mac in macs {
                #expect(mac.jargonBytes == Data(text.utf8), "\(what) \(mac.name), round \(round): \(mac.jargonText.debugDescription)",
                        sourceLocation: sourceLocation)
            }
            for mac in macs {
                let report = sync(mac)
                #expect(report.uploaded.isEmpty && !report.jargonChanged && report.outcome == .synced,
                        "\(what) \(mac.name) isn't quiet in round \(round): \(report)", sourceLocation: sourceLocation)
            }
        }
        #expect((try? cloudText()) == text, "\(what) iCloud's file", sourceLocation: sourceLocation)
    }

    func removeCopy(of mac: ProbeMac) { try? FileManager.default.removeItem(at: Self.copyURL(mac)) }

    static func copyURL(_ mac: ProbeMac) -> URL { mac.engine.stateURL.deletingLastPathComponent().appendingPathComponent("jargon-base.json") }
}

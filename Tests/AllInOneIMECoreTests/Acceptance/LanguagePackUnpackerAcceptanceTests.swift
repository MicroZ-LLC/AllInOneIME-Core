import AllInOneIMETestSupport
import Foundation
import Testing
@testable import AllInOneIMECore

@Suite("A language pack is unpacked by the app's own unpacker when it has one")
struct LanguagePackUnpackerAcceptanceTests {
    struct Broken: Error, Equatable { let what: String }

    struct NoTar: ProcessLauncher {
        let asked = Locked<[LaunchSpec]>(initialState: [])
        let system = Platform.systemProcesses

        var canLaunch: Bool { system.canLaunch }
        var environment: [String: String] { system.environment }
        var loginEnvironment: [String: String] { system.loginEnvironment }
        var programs: [URL] { asked.withLock { $0.map(\.executable) } }
        func isRunnable(_ program: URL) -> Bool { system.isRunnable(program) }

        func launch(_ spec: LaunchSpec) throws -> any LaunchedProcess {
            asked.withLock { $0.append(spec) }
            throw Broken(what: "no program is launched here")
        }

        func here<T>(_ body: () async throws -> T) async rethrows -> T {
            var platform = Platform.current
            platform.processes = self
            return try await Platform.$override.withValue(platform) { try await body() }
        }
    }

    struct Call: Equatable, Sendable {
        var archive: Data?
        var folderExists: Bool
        var alreadyInFolder: [String]?
        var isStopped: Bool
    }

    enum Ending: String, CaseIterable, Sendable { case cancelled, anotherError, asIfDone }

    static let archive = Data("only the unpacker can read this archive".utf8)

    static func files(_ version: String, id: String = "zh-pinyin") -> [String: String] {
        ["pack.json": #"{"id":"\#(id)","version":"\#(version)"}"#, "default.yaml": "config_version: \(version)",
         "rime_ice.schema.yaml": "schema: {}", "build/rime_ice.table.bin": "table \(version)",
         "cn_dicts/8105.dict.yaml": "dictionary \(version)", "only-in-\(version).txt": version]
    }

    static func write(_ files: [String: String], to folder: URL) throws {
        for (path, text) in files {
            let file = folder.appendingPathComponent(path)
            try FileManager.default.createDirectory(at: file.deletingLastPathComponent(), withIntermediateDirectories: true)
            try Data(text.utf8).write(to: file)
        }
    }

    func library(_ lib: TestPackLibrary, _ unpacker: LanguagePackLibrary.Unpacker?) -> LanguagePackLibrary {
        var library = lib.library()
        library.unpacker = unpacker
        return library
    }

    func offer(_ version: String, in lib: TestPackLibrary, sha256: String? = nil) throws {
        try lib.serveIndex([lib.publish(Self.archive, version: version, sha256: sha256)])
    }

    func install(_ version: String, in lib: TestPackLibrary) async throws {
        try offer(version, in: lib)
        try await library(lib) { _, folder, _ in try Self.write(Self.files(version), to: folder) }.install(.chinesePinyin)
    }

    func names(_ lib: TestPackLibrary) -> [String] {
        ((try? FileManager.default.contentsOfDirectory(atPath: lib.store.directory.path)) ?? []).sorted()
    }

    func installedFiles(_ lib: TestPackLibrary) throws -> [String: String] {
        let folder = lib.store.folder(.chinesePinyin)
        var found: [String: String] = [:]
        for path in try FileManager.default.subpathsOfDirectory(atPath: folder.path) {
            guard let text = try? String(contentsOf: folder.appendingPathComponent(path), encoding: .utf8) else { continue }
            found[path.replacingOccurrences(of: "\\", with: "/")] = text
        }
        found["install.json"] = nil
        return found
    }

    func expectOnlyTheOldPack(_ version: String?, in lib: TestPackLibrary, _ what: Comment) throws {
        #expect(lib.store.installed(.chinesePinyin)?.version == version, what)
        #expect(names(lib) == (version == nil ? [] : ["zh-pinyin"]), what)
        if let version { #expect(try installedFiles(lib) == Self.files(version), what) }
    }

    @Test func thereIsNoneUnlessTheAppSetsIt() {
        #expect(LanguagePackLibrary().unpacker == nil)
    }

    @Test func itGetsTheDownloadAndAnEmptyFolderAndWhatItWritesIsInstalled() async throws {
        let lib = TestPackLibrary()
        defer { lib.cleanUp() }
        let calls = Locked<[Call]>(initialState: [])
        let programs = NoTar()
        for version in ["1.0.0", "1.1.0"] {
            try offer(version, in: lib)
            let library = library(lib) { archive, folder, isStopped in
                var isFolder: ObjCBool = false
                let exists = FileManager.default.fileExists(atPath: folder.path, isDirectory: &isFolder)
                let call = Call(archive: try? Data(contentsOf: archive), folderExists: exists && isFolder.boolValue,
                                alreadyInFolder: try? FileManager.default.contentsOfDirectory(atPath: folder.path),
                                isStopped: isStopped())
                calls.withLock { $0.append(call) }
                try Self.write(Self.files(version), to: folder)
            }
            let record = try await programs.here { try await library.install(.chinesePinyin) }
            #expect(record == LanguagePackRecord(id: "zh-pinyin", version: version, source: .library,
                                                 sha256: PluginLibrary.sha256(Self.archive)))
            #expect(lib.store.installed(.chinesePinyin) == record)
            try expectOnlyTheOldPack(version, in: lib, "what the unpacker wrote, and no work folder")
        }
        let call = Call(archive: Self.archive, folderExists: true, alreadyInFolder: [], isStopped: false)
        #expect(calls.withLock { $0 } == [call, call])
        #expect(programs.programs.isEmpty, "tar was asked too")
    }

    @Test(arguments: [nil, "1.0.0"])
    func anErrorItThrowsIsTheInstallsAndChangesNothing(installed: String?) async throws {
        let lib = TestPackLibrary()
        defer { lib.cleanUp() }
        if let installed { try await install(installed, in: lib) }
        try offer("1.1.0", in: lib)
        let programs = NoTar()

        let refusing = library(lib) { _, folder, _ in
            try Self.write(["pack.json": "half of it"], to: folder)
            throw LanguagePackError.unpack("it is cut")
        }
        await #expect(throws: LanguagePackError.unpack("it is cut")) {
            try await programs.here { try await refusing.install(.chinesePinyin) }
        }
        try expectOnlyTheOldPack(installed, in: lib, "after LanguagePackError.unpack")

        let broken = library(lib) { _, folder, _ in
            try Self.write(Self.files("1.1.0"), to: folder)
            throw Broken(what: "the last byte")
        }
        await #expect(throws: Broken(what: "the last byte")) {
            try await programs.here { try await broken.install(.chinesePinyin) }
        }
        try expectOnlyTheOldPack(installed, in: lib, "after an error of the unpacker's own")
        #expect(programs.programs.isEmpty, "tar was asked after the unpacker failed")
    }

    @Test func aDownloadWithAnotherHashNeverReachesIt() async throws {
        let lib = TestPackLibrary()
        defer { lib.cleanUp() }
        try await install("1.0.0", in: lib)
        let calls = Locked(initialState: 0)
        let library = library(lib) { _, folder, _ in
            calls.withLock { $0 += 1 }
            try Self.write(Self.files("1.1.0"), to: folder)
        }
        try offer("1.1.0", in: lib, sha256: String(repeating: "a", count: 64))
        await #expect(throws: LanguagePackError.hashMismatch) { try await library.install(.chinesePinyin) }
        try lib.serveIndex([lib.publish(Self.archive, version: "1.1.0", size: Self.archive.count + 1)])
        await #expect(throws: LanguagePackError.hashMismatch) { try await library.install(.chinesePinyin) }
        #expect(calls.withLock { $0 } == 0)
        try expectOnlyTheOldPack("1.0.0", in: lib, "after a wrong hash")
    }

    static let refusedContents: [String: [String: String]] = [
        "nothing at all": [:],
        "no pack.json": files("1.1.0").filter { $0.key != "pack.json" },
        "another version": files("1.2.0"),
        "another pack": files("1.1.0", id: "ko-hangul"),
        "a table missing": files("1.1.0").filter { $0.key != "build/rime_ice.table.bin" },
        "code": files("1.1.0").merging(["opencc/x.dylib": "MZ"]) { $1 },
    ]

    @Test(arguments: refusedContents.keys.sorted())
    func whatItWritesIsCheckedLikeAnyPack(what: String) async throws {
        let lib = TestPackLibrary()
        defer { lib.cleanUp() }
        try await install("1.0.0", in: lib)
        try offer("1.1.0", in: lib)
        let written = try #require(Self.refusedContents[what])
        let library = library(lib) { _, folder, _ in try Self.write(written, to: folder) }
        do {
            try await library.install(.chinesePinyin)
            Issue.record("a pack with \(what) was installed")
        } catch LanguagePackError.invalidContent {
            try expectOnlyTheOldPack("1.0.0", in: lib, "after \(what)")
        }
    }

    @Test(.timeLimit(.minutes(3)), arguments: Ending.allCases)
    func cancellingTheInstallTellsItToStop(ending: Ending) async throws {
        let lib = TestPackLibrary()
        defer { lib.cleanUp() }
        try await install("1.0.0", in: lib)
        try offer("1.1.0", in: lib)
        let answers = Locked<[Bool]>(initialState: [])
        let library = library(lib) { _, folder, isStopped in
            try Self.write(Self.files("1.1.0"), to: folder)
            answers.withLock { $0.append(isStopped()) }
            let end = Date() + 60
            while !isStopped(), Date() < end { Thread.sleep(forTimeInterval: 0.01) }
            answers.withLock { $0.append(isStopped()) }
            switch ending {
            case .cancelled: throw LanguagePackError.cancelled
            case .anotherError: throw Broken(what: "stopped")
            case .asIfDone: return
            }
        }
        let install = Task { try await library.install(.chinesePinyin) }
        #expect(await Timing.eventually { answers.withLock { !$0.isEmpty } }, "the unpacker was never called")
        install.cancel()
        await #expect(throws: LanguagePackError.cancelled) { try await install.value }
        #expect(answers.withLock { $0 } == [false, true], "isStopped before and after the install was cancelled")
        try expectOnlyTheOldPack("1.0.0", in: lib, "after a cancelled install")
    }

    @Test func withoutOneTheSystemsTarIsAsked() async throws {
        let lib = TestPackLibrary()
        defer { lib.cleanUp() }
        try offer("1.0.0", in: lib)
        let programs = NoTar()
        let library = library(lib, nil)
        await #expect(throws: (any Error).self) { try await programs.here { try await library.install(.chinesePinyin) } }
        #expect(programs.programs == [LanguagePackLibrary.systemTar])
        try expectOnlyTheOldPack(nil, in: lib, "after tar couldn't start")
    }

    @Test func theUnpackItselfTakesOneOrTheOther() async throws {
        let lib = TestPackLibrary()
        defer { lib.cleanUp() }
        let folder = lib.root.appendingPathComponent("data", isDirectory: true)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        let archive = lib.root.appendingPathComponent("pack.tar.xz")
        let given = Locked<[URL]>(initialState: [])
        let programs = NoTar()
        try await programs.here {
            try await LanguagePackLibrary.unpackUnlessCancelled(archive, into: folder, with: { archive, folder, _ in
                given.withLock { $0 = [archive, folder] }
            })
        }
        #expect(given.withLock { $0 } == [archive, folder])
        #expect(programs.programs.isEmpty)
        await #expect(throws: (any Error).self) {
            try await programs.here { try await LanguagePackLibrary.unpackUnlessCancelled(archive, into: folder, with: nil) }
        }
        #expect(programs.programs == [LanguagePackLibrary.systemTar])
    }

    @Test(.enabled(if: Available.packArchives, "no language packs on Linux yet"))
    func withoutOneARealArchiveIsUnpackedByTar() async throws {
        let lib = TestPackLibrary()
        defer { lib.cleanUp() }
        try lib.serveIndex([lib.publish(try lib.archive(files: Self.files("1.0.0")))])
        try await library(lib, nil).install(.chinesePinyin)
        try expectOnlyTheOldPack("1.0.0", in: lib, "what tar unpacked")
    }
}

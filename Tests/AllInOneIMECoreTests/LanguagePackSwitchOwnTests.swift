import AllInOneIMETestSupport
import CryptoKit
import Foundation
import Testing
@testable import AllInOneIMECore

private struct AnyTar: ProcessLauncher {
    let system = Platform.systemProcesses
    var canLaunch: Bool { system.canLaunch }
    var environment: [String: String] { system.environment }
    var loginEnvironment: [String: String] { system.loginEnvironment }
    func isRunnable(_ program: URL) -> Bool { system.isRunnable(program) }
    func launch(_ spec: LaunchSpec) throws -> any LaunchedProcess {
        var spec = spec
        #if os(Linux)
        spec.arguments = spec.arguments.filter { !$0.hasPrefix("--") }.map { $0 == "-J" ? "-z" : $0 }
        #endif
        return try system.launch(spec)
    }
}

private final class FakeShell: Sendable {
    struct State {
        var quiet: [Bool] = []
        var onWait: [@Sendable () throws -> Void] = []
        var types: [Bool] = []
        var config: Config?
        var free: Int64?
        var reloads = 0
        var onStep: (@Sendable (String) -> Void)?
    }
    let state = Locked(initialState: State(config: Config.fresh))

    func shell(trial: Bool = true) -> LanguagePackShell {
        let types: @Sendable () async -> Bool = {
            self.step("types")
            return self.state.withLock { $0.types.isEmpty ? true : $0.types.removeFirst() }
        }
        return LanguagePackShell(config: { self.state.withLock { $0.config } }, untilQuiet: {
            let (waits, action) = self.state.withLock { state -> (Bool, (@Sendable () throws -> Void)?) in
                guard !state.quiet.isEmpty, state.quiet.removeFirst() else { return (false, nil) }
                return (true, state.onWait.isEmpty ? nil : state.onWait.removeFirst())
            }
            try action?()
            return waits
        }, types: trial ? types : nil, reload: {
            self.state.withLock { $0.reloads += 1 }
            self.step("reload")
        }, freeBytes: { _ in self.state.withLock { $0.free } })
    }

    private func step(_ name: String) { state.withLock { $0.onStep }?(name) }
}

@Suite(.serialized)
struct LanguagePackSwitchOwnTests {
    static let start = Date(timeIntervalSince1970: 1_796_000_000)
    static let later = start + 7 * 3600
    static let zh = LanguagePack.chinesePinyin
    let lib = TestPackLibrary()
    var store: LanguagePackStore { lib.store }

    func publish(_ version: String, pack: LanguagePack = zh, files: [String: String]? = nil) throws -> [String: Any] {
        let folder = lib.root.appendingPathComponent("src-\(UUID().uuidString)", isDirectory: true)
        var all = files ?? ["default.yaml": version, "rime_ice.schema.yaml": "1", "build/rime_ice.table.bin": "1"]
        all["pack.json"] = #"{"id":"\#(pack.id)","version":"\#(version)"}"#
        for (path, text) in all {
            let url = folder.appendingPathComponent(path)
            try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
            try Data(text.utf8).write(to: url)
        }
        let out = lib.root.appendingPathComponent("\(UUID().uuidString).tar.gz")
        let tar = Process()
        tar.executableURL = URL(fileURLWithPath: "/usr/bin/tar")
        tar.arguments = ["-C", folder.path, "-czf", out.path, "."]
        tar.environment = ["COPYFILE_DISABLE": "1", "PATH": "/usr/bin:/bin"]
        try tar.run()
        tar.waitUntilExit()
        var entry = lib.publish(try Data(contentsOf: out), version: version)
        entry["id"] = pack.id
        return entry
    }

    func installOld() async throws {
        try lib.serveIndex([try publish("1.0.0")])
        try await unpacking { _ = try await lib.library().install(Self.zh) }
    }

    func unpacking<T>(_ body: () async throws -> T) async rethrows -> T {
        try await Platform.$override.withValue(Platform(processes: AnyTar())) { try await body() }
    }

    func run(_ shell: LanguagePackShell, at now: Date = start) async -> LanguagePackAutoUpdate.Outcome {
        await unpacking { await LanguagePackAutoUpdate.run(library: lib.library(), config: Config.fresh, now: now, shell: shell) }
    }

    func click(_ shell: LanguagePackShell, _ pack: LanguagePack = zh) async throws -> LanguagePackRecord {
        try await unpacking { try await LanguagePackAutoUpdate.install(pack, library: lib.library(), shell: shell) }
    }

    var version: String? { store.installed(Self.zh)?.version }
    var names: [String] { ((try? FileManager.default.contentsOfDirectory(atPath: store.directory.path)) ?? []).sorted() }
    var asked: [String] { LibraryStubProtocol.asked(host: lib.host) }
    var downloads: Int { asked.filter { $0.contains("/assets/") }.count }
    var indexReads: Int { asked.filter { $0.hasSuffix("packs.json") }.count }
    static let record = ".zh-pinyin.autoupdate.json"

    @Test func aGoodTrialLeavesOnlyTheNewPack() async throws {
        defer { lib.cleanUp() }
        try await installOld()
        try lib.serveIndex([try publish("1.1.0")])
        let fake = FakeShell(), reads = indexReads
        guard case .installed = await run(fake.shell()) else { Issue.record("not installed"); return }
        #expect(version == "1.1.0" && names == ["zh-pinyin"], "\(names)")
        #expect(fake.state.withLock { $0.reloads } == 1 && indexReads == reads + 1)
    }

    @Test func aBadTrialGoesBackAndIsNotTriedAgain() async throws {
        defer { lib.cleanUp() }
        try await installOld()
        try lib.serveIndex([try publish("1.1.0")])
        let fake = FakeShell()
        fake.state.withLock { $0.types = [true, false] }
        #expect(await run(fake.shell()) == .failed)
        #expect(version == "1.0.0" && names == [Self.record, "zh-pinyin"], "\(names)")
        #expect(fake.state.withLock { $0.reloads } == 2 && store.autoUpdateKeepsFailing(Self.zh))
        let loaded = downloads
        #expect(await run(fake.shell(), at: Self.later) == .upToDate)
        #expect(downloads == loaded && store.autoUpdateRecord(Self.zh)?.refused == true)

        LibraryStubProtocol.serve(lib.base + "packs.json.sig", Data("no signature".utf8))
        #expect(await run(fake.shell(), at: Self.later) == .failed)
        #expect(store.autoUpdateRecord(Self.zh)?.refuses("1.1.0") == true)

        try lib.serveIndex([try publish("1.1.0")])
        fake.state.withLock { $0.types = [true, false] }
        await #expect(throws: LanguagePackError.doesNotType(Self.zh.id)) { try await click(fake.shell()) }
        #expect(version == "1.0.0")
        #expect(try await click(fake.shell()).version == "1.1.0")
        #expect(names == ["zh-pinyin"], "\(names)")
    }

    @Test func neitherTypedKeepsTheNewOne() async throws {
        defer { lib.cleanUp() }
        try await installOld()
        try lib.serveIndex([try publish("1.1.0")])
        let fake = FakeShell()
        fake.state.withLock { $0.types = [false, false] }
        _ = await run(fake.shell())
        #expect(version == "1.1.0" && names == ["zh-pinyin"], "\(names)")
    }

    @Test func aRecordThatCannotBeWrittenChangesNothing() async throws {
        defer { lib.cleanUp() }
        try await installOld()
        try lib.serveIndex([try publish("1.1.0")])
        try FileManager.default.createDirectory(at: store.autoUpdateFile(Self.zh).appendingPathComponent("x"), withIntermediateDirectories: true)
        let fake = FakeShell()
        #expect(await run(fake.shell()) == .failed)
        await #expect(throws: (any Error).self) { try await click(fake.shell()) }
        #expect(version == "1.0.0" && names == [Self.record, "zh-pinyin"] && fake.state.withLock { $0.reloads } == 0, "\(names)")
    }

    @Test(arguments: [0, 1])
    func aWaitReadsEverythingAgain(before: Int) async throws {
        defer { lib.cleanUp() }
        let quiet = Array(repeating: false, count: before) + [true]
        try await installOld()
        let entry = try publish("1.1.0"), old = JSON(try publish("1.0.0")), next = JSON(try publish("1.2.0"))
        let lib = lib

        try lib.serveIndex([entry])
        let withdrawn = FakeShell()
        withdrawn.state.withLock { $0.quiet = quiet; $0.onWait = [{ try lib.serveIndex(old.packs) }] }
        #expect(await run(withdrawn.shell()) == .upToDate)
        #expect(version == "1.0.0" && names == ["zh-pinyin"], "\(names)")

        try lib.serveIndex([entry])
        let unread = FakeShell()
        unread.state.withLock {
            $0.quiet = quiet
            $0.onWait = [{ LibraryStubProtocol.serve(lib.base + "packs.json.sig", Data("x".utf8)) }]
        }
        #expect(await run(unread.shell()) == .failed)
        #expect(names == ["zh-pinyin"], "\(names)")

        try lib.serveIndex([entry])
        let stopped = FakeShell()
        stopped.state.withLock { $0.quiet = quiet; $0.config = nil }
        #expect(await run(stopped.shell()) == .off)
        #expect(names == ["zh-pinyin"], "\(names)")

        let replaced = FakeShell()
        replaced.state.withLock { $0.quiet = quiet; $0.onWait = [{ try lib.serveIndex(next.packs) }] }
        _ = await run(replaced.shell())
        #expect(version == "1.2.0" && names == ["zh-pinyin"], "\(names)")
    }

    @Test func theUnpackedFolderIsUsedAgain() async throws {
        defer { lib.cleanUp() }
        try await installOld()
        try lib.serveIndex([try publish("1.1.0")])
        let fake = FakeShell(), before = downloads, reads = indexReads
        fake.state.withLock { $0.quiet = [false, true] }
        _ = await run(fake.shell())
        #expect(version == "1.1.0" && downloads == before + 1 && indexReads == reads + 2)
    }

    @Test func noRoomIsNotCounted() async throws {
        defer { lib.cleanUp() }
        try await installOld()
        try lib.serveIndex([try publish("1.1.0")])
        let fake = FakeShell(), before = downloads
        fake.state.withLock { $0.free = 10 }
        #expect(await run(fake.shell()) == .waiting)
        await #expect(throws: CocoaError(.fileWriteOutOfSpace)) { try await click(fake.shell()) }
        #expect(downloads == before && names == ["zh-pinyin"], "\(names)")
    }

    @Test func aProcessKilledAtAnyStepIsSettled() async throws {
        defer { lib.cleanUp() }
        try await installOld()
        try lib.serveIndex([try publish("1.1.0")])
        let fake = FakeShell(), root = lib.root, live = store
        let settled = Locked<[String]>(initialState: [])
        fake.state.withLock {
            $0.types = [true, false]
            $0.onStep = { name in
                let copy = LanguagePackStore(directory: root.appendingPathComponent("copy-\(UUID().uuidString)", isDirectory: true))
                try? FileManager.default.copyItem(at: live.directory, to: copy.directory)
                let swapped = copy.settle(Self.zh)
                let again = copy.settle(Self.zh)
                let spare = FileManager.default.fileExists(atPath: copy.spare(Self.zh).path)
                settled.withLock { $0.append("\(name) \(swapped) \(again) \(copy.installed(Self.zh)?.version ?? "none") \(spare)") }
            }
        }
        #expect(await run(fake.shell()) == .failed)
        #expect(settled.withLock { $0 } == ["types false false 1.0.0 false", "reload true false 1.0.0 false",
                                            "types true false 1.0.0 false", "reload false false 1.0.0 false"])
    }

    @Test func aSpareWithoutARecordIsDeletedAndOldLeftoversGo() async throws {
        defer { lib.cleanUp() }
        try await installOld()
        let files = FileManager.default
        try files.copyItem(at: store.folder(Self.zh), to: store.spare(Self.zh))
        #expect(!store.settle(Self.zh) && names == ["zh-pinyin"])
        for (name, age) in [(".zh-pinyin.tmp-a", 90_000.0), (".zh-pinyin.removing-a", 90_000), (".zh-pinyin.tmp-b", 60), (".other.tmp-a", 90_000)] {
            let url = store.directory.appendingPathComponent(name)
            try files.createDirectory(at: url, withIntermediateDirectories: true)
            try files.setAttributes([.modificationDate: Date() - age], ofItemAtPath: url.path)
        }
        store.clearLeftovers()
        #expect(names == [".other.tmp-a", ".zh-pinyin.tmp-b", "zh-pinyin"], "\(names)")
    }

    @Test(arguments: [LanguagePack.koreanHangul, .hindiPhonetic])
    func anUnreadableTableIsRefused(pack: LanguagePack) async throws {
        defer { lib.cleanUp() }
        let table = try #require(pack.requiredFiles.last)
        try lib.serveIndex([try publish("1.0.0", pack: pack, files: [table: "{}"])])
        await #expect(throws: LanguagePackError.invalidContent("its table can't be read")) { try await click(FakeShell().shell(), pack) }
        #expect(names.isEmpty, "\(names)")
    }

    @Test(arguments: [1, 2])
    func aCancelCountsOnlyBeforeTheSwap(call: Int) async throws {
        defer { lib.cleanUp() }
        try await installOld()
        try lib.serveIndex([try publish("1.1.0")])
        let fake = FakeShell(), calls = Locked(initialState: 0), task = Locked<Task<Void, Never>?>(initialState: nil)
        let begun = AsyncStream.makeStream(of: Void.self)
        fake.state.withLock {
            $0.onStep = { name in
                guard name == "types", calls.withLock({ $0 += 1; return $0 }) == call else { return }
                task.withLock { $0?.cancel() }
            }
        }
        let shell = fake.shell()
        task.withLock {
            $0 = Task {
                for await _ in begun.stream { break }
                _ = await run(shell)
            }
        }
        begun.continuation.yield()
        await task.withLock { $0 }?.value
        #expect(version == (call == 1 ? "1.0.0" : "1.1.0") && names == ["zh-pinyin"], "\(names)")
    }

    @Test func aPackRemovedDuringItsTrialStaysRemoved() async throws {
        defer { lib.cleanUp() }
        try await installOld()
        try lib.serveIndex([try publish("1.1.0")])
        let fake = FakeShell(), store = store
        fake.state.withLock { $0.types = [true, false]; $0.onStep = { if $0 == "reload" { try? store.remove(Self.zh) } } }
        #expect(await run(fake.shell()) == .notInstalled)
        #expect(version == nil && !names.contains { $0 == "zh-pinyin" || $0.hasSuffix(".spare") || $0 == Self.record }, "\(names)")
    }

    @Test func anOldRecordIsRead() throws {
        let data = Data(#"{"target":"1.1.0","failures":2,"failed":0}"#.utf8)
        let record = try JSONDecoder().decode(LanguagePackAutoUpdate.Record.self, from: data)
        #expect(record.refused == nil && record.failures == 2)
    }

    @Test func aFirstInstallHasNoTrialAndReloads() async throws {
        defer { lib.cleanUp() }
        try lib.serveIndex([try publish("1.0.0")])
        let fake = FakeShell()
        fake.state.withLock { $0.types = [false, false] }
        #expect(try await click(fake.shell()).version == "1.0.0")
        #expect(fake.state.withLock { $0.reloads == 1 && $0.types.count == 2 } && names == ["zh-pinyin"])
        await #expect(throws: LanguagePackError.noNewerVersion(Self.zh.id)) { try await click(fake.shell()) }
    }
}

private struct JSON: @unchecked Sendable {
    let packs: [[String: Any]]
    init(_ pack: [String: Any]) { packs = [pack] }
}

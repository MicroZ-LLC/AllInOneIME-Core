import AllInOneIMETestSupport
import Foundation
import Testing
@testable import AllInOneIMECore

@Suite(.serialized)
struct AuditCReviewPersonalDictionaryTests {
    let base: AuditCPersonalDictionaryTests
    var folder: URL { base.folder }

    init() throws {
        base = try AuditCPersonalDictionaryTests()
    }

    final class FailingTableGate: @unchecked Sendable {
        struct Failed: Error {}
        let reached = DispatchSemaphore(value: 0), release = DispatchSemaphore(value: 0)
        private let armed = Locked(initialState: true)
        let place: Data?

        init(place: Data? = nil) { self.place = place }

        func pass(_ url: URL) throws {
            guard url.lastPathComponent.hasSuffix(".dict.yaml"),
                  url.deletingLastPathComponent().lastPathComponent == "allinoneime_personal",
                  armed.withLock({ on in defer { on = false }; return on }) else { return }
            if let place { try place.write(to: url) }
            reached.signal()
            _ = release.wait(timeout: .now() + 20)
            throw Failed()
        }
    }

    func store(failing gate: FailingTableGate) -> PersonalDictionaryStore {
        var store = base.store()
        store.beforeWrite = { try gate.pass($0) }
        return store
    }

    func manifestNames() -> [String] {
        let url = folder.appendingPathComponent("manifest.json")
        guard let data = try? Data(contentsOf: url),
              let manifest = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              let dictionaries = manifest["dictionaries"] as? [[String: Any]] else { return [] }
        return dictionaries.compactMap { $0["name"] as? String }
    }

    @Test func aFailedFirstImportNeverRemovesAnImportCommittedMeanwhile() throws {
        #expect(!FileManager.default.fileExists(atPath: folder.path), "the personal folder is there before the first import")
        let gate = FailingTableGate()
        let failing = AuditCPersonalDictionaryTests.Import(store(failing: gate), from: try base.source("team_alpha", rows: 500))
        try #require(gate.reached.wait(timeout: .now() + 10) == .success, "the first import never got to its table")

        let committed = try base.store().importDictionary(from: try base.source("team_beta"), fuzzyPinyin: ["n-l"])
        try #require(try base.store().list() == [committed], "the second import isn't listed once done")

        gate.release.signal()
        try #require(failing.done.wait(timeout: .now() + 20) == .success, "the first import never finished")
        if case .success = failing.result { Issue.record("the first import's table write didn't fail") }

        let listed = try base.store().list()
        #expect(listed == [committed], "after the first import failed, the list is \(listed.map(\.name)): the second import's dictionary lost")
        let tables = (try? FileManager.default.contentsOfDirectory(atPath: folder.path))?.filter { $0.hasSuffix(".dict.yaml") } ?? []
        #expect(tables.count == 1, "the personal folder's tables: \(tables) (the folder there: \(FileManager.default.fileExists(atPath: folder.path)))")
        base.expectConsistent(listed: 1)
    }

    @Test func recoveryNeverListsATableWhoseImportHasntCommitted() throws {
        let elsewhere = try AuditCPersonalDictionaryTests()
        _ = try elsewhere.store().importDictionary(from: try elsewhere.source("team_beta"), fuzzyPinyin: ["n-l"])
        let written = try #require(try FileManager.default.contentsOfDirectory(atPath: elsewhere.folder.path)
            .first { $0.hasPrefix("dict_") && $0.hasSuffix(".dict.yaml") }, "no table written elsewhere")
        let table = try Data(contentsOf: elsewhere.folder.appendingPathComponent(written))

        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        let gate = FailingTableGate(place: table)
        let held = AuditCPersonalDictionaryTests.Import(store(failing: gate), from: try base.source("team_beta"))
        try #require(gate.reached.wait(timeout: .now() + 10) == .success, "the import never got to its table")

        let meanwhile = try base.store().list()
        #expect(!meanwhile.contains { $0.name == "team_beta" }, "listed before its import committed: \(meanwhile.map(\.name))")
        let other = try base.store().importDictionary(from: try base.source("team_alpha"), fuzzyPinyin: ["n-l"])
        #expect(!manifestNames().contains("team_beta"), "the other import's manifest lists the import not committed: \(manifestNames())")

        gate.release.signal()
        try #require(held.done.wait(timeout: .now() + 20) == .success, "the held import never finished")
        if case .success = held.result { Issue.record("the held import's table write didn't fail") }
        #expect(try base.store().list() == [other])
        #expect(!manifestNames().contains("team_beta"), "the manifest lists the import that failed: \(manifestNames())")
        base.expectConsistent(listed: 1)
    }
}

import AllInOneIMETestSupport
import CryptoKit
import Foundation
import Testing
@testable import AllInOneIMECore

struct TestGrammar {
    var units = [UInt32](repeating: 0, count: 512)
    var format = "Rime::Grammar/1.0"
    var trieOffset: UInt32 = 4
    var tail = Data()

    var data: Data {
        var bytes = Data(format.utf8)
        bytes.append(Data(count: 36 - bytes.count))
        for word in [UInt32(units.count), trieOffset] + units { withUnsafeBytes(of: word.littleEndian) { bytes.append(contentsOf: $0) } }
        return bytes + tail
    }
}

@Suite struct GrammarFileTests {
    private func check(_ data: Data) throws {
        let file = TestScratch.temporary("grammar-\(UUID().uuidString)")
        try data.write(to: file)
        defer { try? FileManager.default.removeItem(at: file) }
        try GrammarFile.checkNow(file)
    }

    private func grammar(_ unit: UInt32, at position: Int) -> Data {
        var grammar = TestGrammar()
        grammar.units[position] = unit
        return grammar.data
    }

    @Test func aWholeGrammarPasses() throws {
        try check(TestGrammar().data)
        try check(grammar(1 << 10, at: 3))
        try check(grammar(1 << 31 | 0x7FFF_FFFF, at: 3))
        try check(grammar(1 << 9 | 1 << 10, at: 0))
    }

    @Test func aLookupThatWouldLeaveTheFileIsRefused() {
        #expect(throws: LanguagePackError.self) { try check(grammar(512 << 10, at: 3)) }
        #expect(throws: LanguagePackError.self) { try check(grammar(1 << 9 | 2 << 10, at: 3)) }
        #expect(throws: LanguagePackError.self) { try check(grammar(1 << 31 | 512 << 10, at: 0)) }
        #expect(throws: LanguagePackError.self) { try check(grammar(0x1F_FFFF << 10, at: 511)) }
    }

    private func path(values: Int) -> Data {
        var grammar = TestGrammar(units: [UInt32](repeating: 0, count: 256 * 16))
        grammar.units[0] = 256 << 10
        for step in 1..<15 {
            let (position, next) = (step * 256 + 1, (step + 1) * 256)
            grammar.units[position] = UInt32(position ^ next) << 10 | (step <= values ? 1 << 8 : 0) | 1
        }
        return grammar.data
    }

    @Test func noMoreMatchesThanALookupHasRoomFor() throws {
        try check(path(values: 8))
        #expect(throws: LanguagePackError.self) { try check(path(values: 9)) }
    }

    @Test func aCancelledCheckStops() throws {
        let file = TestScratch.temporary("grammar-\(UUID().uuidString)")
        try TestGrammar().data.write(to: file)
        defer { try? FileManager.default.removeItem(at: file) }
        #expect(throws: LanguagePackError.cancelled) { try GrammarFile.checkNow(file) { true } }
    }

    @Test func anythingElseIsRefused() {
        let whole = TestGrammar().data
        for data in [Data(), Data("<html>Not Found</html>".utf8), whole.prefix(43), whole.dropLast(), whole.dropLast(4),
                     TestGrammar(tail: Data([0])).data, TestGrammar(units: []).data, TestGrammar(units: [0, 0, 0]).data,
                     TestGrammar(format: "Rime::Grammar/2.0").data, TestGrammar(format: "Rime::Grammar/1.0x").data,
                     TestGrammar(trieOffset: 8).data] {
            #expect(throws: LanguagePackError.self, "\(data.count) bytes") { try check(data) }
        }
    }
}

@Suite struct AuthorFileTests {
    private static let pack = LanguagePack.chineseSentences
    private static let day = 86_400.0
    private let lib = TestPackLibrary()
    private var address: String { "https://\(lib.host)/author/model.gram" }

    private func serve(_ data: Data, announced: Int? = nil) {
        LibraryStubProtocol.serve(address, data, headers: ["Content-Length": "\(announced ?? data.count)"])
    }

    private func offer(_ files: [[String: Any]]? = nil) throws {
        let files = files ?? [["id": "zh-sentences", "url": address, "maxSize": 10_000]]
        let index = try JSONSerialization.data(withJSONObject: ["schema": 1, "packs": [], "authorFiles": files])
        LibraryStubProtocol.serve(lib.base + "packs.json", index)
        LibraryStubProtocol.serve(lib.base + "packs.json.sig", Data(try lib.key.signature(for: index).base64EncodedString().utf8))
    }

    private func install(free: Int64? = nil) async throws -> LanguagePackRecord {
        let shell = LanguagePackShell(config: { Config.fresh }, untilQuiet: { false }, types: nil, reload: {}, freeBytes: { _ in free })
        return try await LanguagePackAutoUpdate.install(Self.pack, library: lib.library(), shell: shell)
    }

    private var leftovers: [String] {
        ((try? FileManager.default.contentsOfDirectory(atPath: lib.store.directory.path)) ?? []).filter { $0.contains(".tmp-") }
    }

    @Test func theAuthorsCurrentFileInstallsWithItsSource() async throws {
        defer { lib.cleanUp() }
        let model = TestGrammar().data
        serve(model)
        try offer()
        #expect(try await lib.library().offersAuthorFile(of: Self.pack))
        let record = try await install()
        #expect(lib.store.installed(Self.pack) == record && record.sha256 == PluginLibrary.sha256(model))
        let folder = lib.store.folder(Self.pack)
        #expect(try Data(contentsOf: folder.appendingPathComponent(SentenceModel.fileName)) == model)
        let source = try String(contentsOf: folder.appendingPathComponent("ATTRIBUTION.txt"), encoding: .utf8)
        #expect(source.contains("amzxyz") && source.contains("CC BY 4.0") && source.contains(SentenceModel.sourcePage.absoluteString))
        #expect(leftovers.isEmpty)
    }

    @Test func aFileTheAuthorReplacedInstallsWithNoNewIndex() async throws {
        defer { lib.cleanUp() }
        serve(TestGrammar().data)
        try offer()
        let first = try await install()
        try lib.store.remove(Self.pack)
        serve(TestGrammar(units: [UInt32](repeating: 0, count: 768)).data)
        #expect(try await install().sha256 != first.sha256)
    }

    @Test func closedMeansNoRowAndNoDownload() async throws {
        defer { lib.cleanUp() }
        serve(TestGrammar().data)
        for closed: [[String: Any]] in [[], [["id": "zh-pinyin", "url": address, "maxSize": 10_000]],
                                       [["id": "zh-sentences", "url": address]],
                                       [["id": "zh-sentences", "url": address, "maxSize": 10_000, "minAppVersion": "99.0.0"]]] {
            try offer(closed)
            #expect(try await lib.library().offersAuthorFile(of: Self.pack) == false)
            await #expect(throws: LanguagePackError.self) { _ = try await install() }
        }
        #expect(!LibraryStubProtocol.asked(host: lib.host).contains(address))
    }

    @Test func closingLeavesAnInstalledModelAlone() async throws {
        defer { lib.cleanUp() }
        serve(TestGrammar().data)
        try offer()
        let record = try await install()
        try offer([])
        #expect(lib.store.installed(Self.pack) == record)
        #expect(SentenceModel.showsRow(typing: .full, installed: true, offered: false))
        #expect(SentenceModel.showsRow(typing: .full, installed: false, offered: true))
        #expect(!SentenceModel.showsRow(typing: .wubi, installed: false, offered: true))
    }

    @Test func aBadFileLeavesNothingBehind() async throws {
        defer { lib.cleanUp() }
        try offer()
        let whole = TestGrammar().data
        let big = TestGrammar(units: [UInt32](repeating: 0, count: 2560)).data
        for (data, announced) in [(Data("not a model".utf8), nil), (big, nil), (whole, whole.count + 4), (whole, whole.count - 4)] {
            serve(data, announced: announced)
            await #expect(throws: LanguagePackError.self, "\(data.count) as \(announced ?? -1)") { _ = try await install() }
            #expect(lib.store.installed(Self.pack) == nil && leftovers.isEmpty)
        }
        LibraryStubProtocol.serve(address, whole)
        await #expect(throws: LanguagePackError.self, "no size announced") { _ = try await install() }
        LibraryStubProtocol.serve(address, whole, status: 404)
        await #expect(throws: LanguagePackError.http(status: 404, file: "model.gram")) { _ = try await install() }
    }

    @Test func aFullDiskStopsItBeforeTheDownload() async throws {
        defer { lib.cleanUp() }
        serve(TestGrammar().data)
        try offer()
        await #expect(throws: CocoaError.self) { _ = try await install(free: 9_000) }
        #expect(!LibraryStubProtocol.asked(host: lib.host).contains(address))
    }

    @Test func onlySecureAddressesAreAsked() async throws {
        defer { lib.cleanUp() }
        for url in ["http://\(lib.host)/author/model.gram", "file:///etc/passwd", ""] {
            try offer([["id": "zh-sentences", "url": url, "maxSize": 10_000]])
            await #expect(throws: LanguagePackError.invalidEntry(url)) { _ = try await install() }
        }
    }

    @Test func aDownloadCutOffIsClearedLater() throws {
        defer { lib.cleanUp() }
        let files = FileManager.default
        let old = lib.store.directory.appendingPathComponent(".zh-sentences.tmp-old", isDirectory: true)
        try files.createDirectory(at: old, withIntermediateDirectories: true)
        try files.setAttributes([.modificationDate: Date() - 2 * Self.day], ofItemAtPath: old.path)
        lib.store.clearLeftovers()
        #expect(!files.fileExists(atPath: old.path))
    }
}

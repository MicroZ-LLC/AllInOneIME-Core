import Foundation
#if canImport(FoundationNetworking)
import FoundationNetworking
#endif
import Testing
@testable import AllInOneIMECore

final class AuthorHostStub: URLProtocol, @unchecked Sendable {
    static let toSecure = "/author/redirect-secure.gram", toPlain = "/author/redirect-plain.gram", stalls = "/author/stalls.gram"

    override class func canInit(with request: URLRequest) -> Bool { [toSecure, toPlain, stalls].contains(request.url?.path ?? "") }
    override class func canonicalRequest(for request: URLRequest) -> URLRequest { request }
    override func stopLoading() {}

    override func startLoading() {
        guard let url = request.url, let host = url.host else { return }
        if url.path == Self.stalls {
            let headers = ["Content-Length": "\(TestGrammar().data.count)"]
            guard let response = HTTPURLResponse(url: url, statusCode: 200, httpVersion: "HTTP/1.1", headerFields: headers) else { return }
            client?.urlProtocol(self, didReceive: response, cacheStoragePolicy: .notAllowed)
            client?.urlProtocol(self, didLoad: TestGrammar().data.prefix(1000))
            return
        }
        let place = "\(url.path == Self.toPlain ? "http" : "https")://\(host)/author/model.gram"
        guard let next = URL(string: place),
              let response = HTTPURLResponse(url: url, statusCode: 302, httpVersion: "HTTP/1.1", headerFields: ["Location": place])
        else { return }
        client?.urlProtocol(self, wasRedirectedTo: URLRequest(url: next), redirectResponse: response)
        client?.urlProtocolDidFinishLoading(self)
    }
}

@Suite("Better long sentences: the download from its author")
struct SentenceModelDownloadAcceptanceTests {
    private static let model = LanguagePack.chineseSentences
    private static let limit = 10_000
    private let lib = TestPackLibrary()

    private var address: String { "https://\(lib.host)/author/model.gram" }
    private func at(_ path: String) -> String { "https://\(lib.host)\(path)" }

    private func library(appVersion: String = "0.8.1") -> LanguagePackLibrary {
        let library = lib.library(appVersion: appVersion)
        library.configuration.protocolClasses = [AuthorHostStub.self, LibraryStubProtocol.self]
        return library
    }

    private func entry(url: String? = nil, maxSize: Any = limit, id: String = "zh-sentences") -> [String: Any] {
        ["id": id, "url": url ?? address, "maxSize": maxSize]
    }

    private func publishIndex(_ fields: [String: Any]) throws {
        let index = try JSONSerialization.data(withJSONObject: ["schema": 1, "packs": []].merging(fields) { $1 })
        LibraryStubProtocol.serve(lib.base + "packs.json", index)
        LibraryStubProtocol.serve(lib.base + "packs.json.sig", Data(try lib.key.signature(for: index).base64EncodedString().utf8))
    }

    private func authorPublishes(_ data: Data, announcing size: Int? = nil) {
        LibraryStubProtocol.serve(address, data, headers: ["Content-Length": "\(size ?? data.count)"])
    }

    @discardableResult
    private func download(progress: @escaping @Sendable (Double) -> Void = { _ in }) async throws -> LanguagePackRecord {
        try await LanguagePackAutoUpdate.install(Self.model, library: library(), progress: progress)
    }

    private var authorWasAsked: Bool { LibraryStubProtocol.asked(host: lib.host).contains { $0.contains("/author/") } }
    private var modelFile: URL { lib.store.folder(Self.model).appendingPathComponent(SentenceModel.fileName) }
    private var onDisk: [String] { (try? FileManager.default.contentsOfDirectory(atPath: lib.store.directory.path)) ?? [] }

    private func grammar(_ units: [Int: UInt32], count: Int = 512) -> Data {
        var grammar = TestGrammar(units: [UInt32](repeating: 0, count: count))
        for (position, unit) in units { grammar.units[position] = unit }
        return grammar.data
    }

    @Test func lookingWhetherItIsOfferedAsksTheAuthorNothing() async throws {
        defer { lib.cleanUp() }
        authorPublishes(TestGrammar().data)
        try publishIndex(["authorFiles": [entry()]])
        #expect(try await library().offersAuthorFile(of: Self.model))
        #expect(!authorWasAsked && onDisk.isEmpty)
        try await download()
        #expect(authorWasAsked && lib.store.installed(Self.model) != nil)
    }

    @Test func theSameSignedIndexServesEveryFileTheAuthorPutsThere() async throws {
        defer { lib.cleanUp() }
        try publishIndex(["authorFiles": [entry()]])
        for count in [512, 1024, 256] {
            let current = grammar([:], count: count)
            authorPublishes(current)
            try await download()
            #expect(try Data(contentsOf: modelFile) == current)
            try lib.store.remove(Self.model)
            #expect(lib.store.installed(Self.model) == nil)
        }
    }

    @Test func anIndexThatIsNotOursOffersNothing() async throws {
        defer { lib.cleanUp() }
        authorPublishes(TestGrammar().data)
        try publishIndex(["authorFiles": [entry()]])
        LibraryStubProtocol.serve(lib.base + "packs.json.sig", Data(Data(count: 64).base64EncodedString().utf8))
        await #expect(throws: LanguagePackError.badSignature) { _ = try await library().offersAuthorFile(of: Self.model) }
        await #expect(throws: LanguagePackError.badSignature) { try await download() }
        #expect(!authorWasAsked)
    }

    @Test func takingTheEntryOutClosesTheDownloadAndKeepsTheInstalledModel() async throws {
        defer { lib.cleanUp() }
        let current = TestGrammar().data
        authorPublishes(current)
        try publishIndex(["authorFiles": [entry()]])
        let record = try await download()
        let asked = LibraryStubProtocol.asked(host: lib.host).filter { $0 == address }.count
        for closed: [String: Any] in [[:], ["authorFiles": []], ["authorFiles": [entry(id: "zh-other")]], ["authorFiles": "none"]] {
            try publishIndex(closed)
            #expect(try await library().offersAuthorFile(of: Self.model) == false)
            #expect(lib.store.installed(Self.model) == record)
            #expect(try Data(contentsOf: modelFile) == current)
        }
        #expect(SentenceModel.showsRow(typing: .full, installed: true, offered: false))
        #expect(!SentenceModel.showsRow(typing: .full, installed: false, offered: false))
        try lib.store.remove(Self.model)
        #expect(lib.store.installed(Self.model) == nil)
        await #expect(throws: LanguagePackError.notOffered("zh-sentences")) { try await download() }
        #expect(LibraryStubProtocol.asked(host: lib.host).filter { $0 == address }.count == asked)
    }

    @Test func onlyAppsNewEnoughAreOfferedIt() async throws {
        defer { lib.cleanUp() }
        var newer = entry()
        newer["minAppVersion"] = "0.8.1"
        try publishIndex(["authorFiles": [newer]])
        #expect(try await library(appVersion: "0.8.0").offersAuthorFile(of: Self.model) == false)
        #expect(try await library(appVersion: "0.8.1").offersAuthorFile(of: Self.model))
        #expect(try await library(appVersion: "0.9.0").offersAuthorFile(of: Self.model))
    }

    @Test func theRowIsForPinyinUnlessTheModelIsInstalled() {
        #expect(!Features.sentenceModel)
        for scheme in PinyinScheme.allCases {
            #expect(SentenceModel.showsRow(typing: scheme, installed: false, offered: true) == scheme.isPinyin)
            #expect(!SentenceModel.showsRow(typing: scheme, installed: false, offered: false))
            #expect(SentenceModel.showsRow(typing: scheme, installed: true, offered: false))
        }
    }

    @Test func otherPacksComeFromTheirOwnListWhateverTheAuthorsListSays() async throws {
        defer { lib.cleanUp() }
        let pinyin: [String: Any] = ["id": "zh-pinyin", "version": "1.2.0", "url": "assets/a.tar.xz",
                                     "sha256": String(repeating: "0", count: 64), "size": 10]
        for files: Any in [[entry(id: "zh-pinyin")], [entry()], [["id": 3]], "broken", NSNull()] {
            try publishIndex(["packs": [pinyin], "authorFiles": files])
            let index = try await library().fetchIndex()
            #expect(library().newest(.chinesePinyin, in: index)?.version == "1.2.0")
            #expect(try await library().offersAuthorFile(of: .chinesePinyin) == false)
        }
        #expect(!LanguagePack.downloadable.contains(Self.model))
    }

    @Test(.enabled(if: HTTPStreamTests.stubsCanRedirect))
    func aRedirectIsFollowedOnlyToASecureAddress() async throws {
        defer { lib.cleanUp() }
        authorPublishes(TestGrammar().data)
        LibraryStubProtocol.serve("http://\(lib.host)/author/model.gram", TestGrammar().data,
                                  headers: ["Content-Length": "\(TestGrammar().data.count)"])
        try publishIndex(["authorFiles": [entry(url: at(AuthorHostStub.toPlain))]])
        await #expect(throws: LanguagePackError.self) { try await download() }
        #expect(!LibraryStubProtocol.asked(host: lib.host).contains { $0.hasPrefix("http://") })
        #expect(onDisk.isEmpty)
        try publishIndex(["authorFiles": [entry(url: at(AuthorHostStub.toSecure))]])
        try await download()
        #expect(lib.store.installed(Self.model) != nil)
    }

    @Test func theLimitIsTheIndexs() async throws {
        defer { lib.cleanUp() }
        let whole = TestGrammar().data
        authorPublishes(whole)
        try publishIndex(["authorFiles": [entry(maxSize: whole.count - 1)]])
        await #expect(throws: LanguagePackError.self) { try await download() }
        authorPublishes(whole, announcing: whole.count - 1)
        await #expect(throws: LanguagePackError.self, "more than it announced") { try await download() }
        for size in [0, -1] {
            try publishIndex(["authorFiles": [entry(maxSize: size)]])
            await #expect(throws: LanguagePackError.self) { try await download() }
        }
        #expect(onDisk.isEmpty)
        authorPublishes(whole)
        try publishIndex(["authorFiles": [entry(maxSize: whole.count)]])
        try await download()
        #expect(lib.store.installed(Self.model) != nil)
    }

    @Test func aRefusedOrCutOffFileLeavesNothing() async throws {
        defer { lib.cleanUp() }
        try publishIndex(["authorFiles": [entry()]])
        let whole = TestGrammar().data
        let files: [(Data, Int)] = [
            (Data("<html>rate limited</html>".utf8), 25), (whole.prefix(1000), whole.count), (whole.prefix(1000), 1000),
            (whole + Data(count: 4), whole.count + 4), (TestGrammar(format: "Rime::Table/4.0").data, whole.count),
        ]
        for (data, size) in files {
            authorPublishes(data, announcing: size)
            await #expect(throws: LanguagePackError.self, "\(data.count) of \(size)") { try await download() }
            #expect(onDisk.isEmpty && lib.store.installed(Self.model) == nil)
        }
    }

    @Test func aCancelledDownloadLeavesNothing() async throws {
        defer { lib.cleanUp() }
        try publishIndex(["authorFiles": [entry(url: at(AuthorHostStub.stalls))]])
        let (started, start) = AsyncStream.makeStream(of: Double.self)
        let running = Task { try await download { start.yield($0) } }
        for await _ in started { break }
        #expect(onDisk.count == 1, "the control: it was under way")
        running.cancel()
        await #expect(throws: LanguagePackError.cancelled) { _ = try await running.value }
        #expect(onDisk.isEmpty)
    }

    @Test func anInstalledModelIsNotTouchedByAnotherDownload() async throws {
        defer { lib.cleanUp() }
        let first = TestGrammar().data
        authorPublishes(first)
        try publishIndex(["authorFiles": [entry()]])
        let record = try await download()
        for next in [Data("broken".utf8), grammar([3: 512 << 10]), grammar([:], count: 1024)] {
            authorPublishes(next)
            await #expect(throws: LanguagePackError.self) { try await download() }
            #expect(lib.store.installed(Self.model) == record && onDisk == ["zh-sentences"])
            #expect(try Data(contentsOf: modelFile) == first)
        }
    }

    @Test func aFileThatSendsALookupOutsideItselfIsRefused() async throws {
        defer { lib.cleanUp() }
        try publishIndex(["authorFiles": [entry()]])
        let far: UInt32 = 1 << 9
        let escapes: [[Int: UInt32]] = [
            [0: 512 << 10], [97: 512 << 10 | 97], [511: 512 << 10 | 1 << 8 | 0xFF], [5: 0x1FFFFF << 10 | 5],
            [5: 2 << 10 | far | 5], [0: 0x3FFFFF << 10 | far], [0: 1 << 31 | 512 << 10], [300: 1024 << 10 | 1 << 8 | 44],
        ]
        for units in escapes {
            authorPublishes(grammar(units))
            await #expect(throws: LanguagePackError.self, "\(units)") { try await download() }
            #expect(onDisk.isEmpty)
        }
        authorPublishes(grammar([0: 256 << 10, 353: 353 << 10 | 1 << 8 | 97, 5: 1 << 10 | far | 5, 256: 1 << 31 | 0x7FFF_FFFF]))
        try await download()
        #expect(lib.store.installed(Self.model) != nil, "the control: edges and a value that stay inside")
    }

    @Test func aFileWithMoreMatchesOnOnePathThanALookupHasRoomForIsRefused() async throws {
        defer { lib.cleanUp() }
        try publishIndex(["authorFiles": [entry()]])
        var units: [Int: UInt32] = [0: 256 << 10, 256: 1 << 31 | 0x7FFF_FFFF]
        for label in 1..<256 { units[256 + label] = UInt32(label) << 10 | 1 << 8 | UInt32(label) }
        authorPublishes(grammar(units))
        await #expect(throws: LanguagePackError.self) { try await download() }
        #expect(onDisk.isEmpty)
    }

    @Test func theAuthorAndTheSourceStayWithTheFile() async throws {
        defer { lib.cleanUp() }
        authorPublishes(TestGrammar().data)
        try publishIndex(["authorFiles": [entry()]])
        try await download()
        let folder = lib.store.folder(Self.model)
        let texts = try FileManager.default.contentsOfDirectory(at: folder, includingPropertiesForKeys: nil)
            .filter { $0.pathExtension == "txt" }.map { try String(contentsOf: $0, encoding: .utf8) }.joined()
        for part in ["amzxyz", "https://github.com/amzxyz/", "CC BY 4.0", "creativecommons.org/licenses/by/4.0"] {
            #expect(texts.contains(part), "\(part)")
        }
        #expect(UIText.sentenceModelSource.contains("amzxyz") && UIText.sentenceModelSource.contains("GitHub"))
        #expect(SentenceModel.sourcePage.scheme == "https" && SentenceModel.sourcePage.host == "github.com")
    }
}

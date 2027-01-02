@testable import AllInOneIMECore
import Foundation
#if canImport(FoundationNetworking)
import FoundationNetworking
#endif
import Testing

struct PinnedDownloadTests {
    private static let body = Data("the model".utf8)
    private static let sum = "36CC7E3D6F6200756C81E18470827E9DAC1C602FCD87761CBB0B8F015611C098"

    private func run(_ responses: [StubURLProtocol.Response], over old: String? = nil) async throws -> (PinnedDownload.Failure?, String?) {
        let host = "pinned-\(UUID().uuidString.lowercased()).example"
        StubURLProtocol.register(host: host, responses)
        let configuration = URLSessionConfiguration.ephemeral
        configuration.protocolClasses = [StubURLProtocol.self]
        let file = FileManager.default.temporaryDirectory.appendingPathComponent(host)
        defer { try? FileManager.default.removeItem(at: file) }
        if let old { try Data(old.utf8).write(to: file) }
        let url = try #require(URL(string: "https://\(host)/model"))
        let pinned = PinnedDownload(url: url, bytes: Int64(Self.body.count), sha256: Self.sum)
        var failure: PinnedDownload.Failure?
        do { try await pinned.run(to: file, configuration: configuration) { _ in } } catch { failure = error as? PinnedDownload.Failure }
        return (failure, try? String(contentsOf: file, encoding: .utf8))
    }

    private func answer(_ status: Int = 200, _ body: Data = Self.body) -> StubURLProtocol.Response {
        StubURLProtocol.Response(status: status, headers: ["Content-Length": "\(body.count)"], chunks: [body])
    }

    @Test func whatIsPinnedIsKept() async throws {
        let (failure, text) = try await run([answer()])
        #expect(failure == nil && text == "the model")
    }

    @Test func whatWasThereStaysUnlessTheDownloadIsWhole() async throws {
        #expect(try await run([answer(200, Data("the modem".utf8))], over: "old") == (.altered, "old"))
        #expect(try await run([answer(404, Data("no".utf8))], over: "old") == (.refused(status: 404), "old"))
        #expect(try await run([answer()], over: "old") == (nil, "the model"))
    }

    @Test func anythingElseIsNotKept() async throws {
        #expect(try await run([answer(200, Data("the modem".utf8))]) == (.altered, nil))
        #expect(try await run([answer(200, Data("the model and more".utf8))]) == (.altered, nil))
        #expect(try await run([answer(404, Data("no".utf8))]) == (.refused(status: 404), nil))
    }

    @Test func aServerThatIsNotThereIsSaid() async throws {
        let none = StubURLProtocol.Response(status: 0, headers: [:], chunks: [], failure: .cannotConnectToHost)
        #expect(try await run([none]) == (.unreachable, nil))
    }
}

import Foundation
#if canImport(FoundationNetworking)
import FoundationNetworking
#endif

protocol HTTPChunks: Sendable {
    func next() async throws -> Data?
    func cancel()
}

extension HTTPStream {
    typealias Answer = (Body, URLResponse)
    typealias Open = @Sendable (URLRequest, URLSession) async throws -> Answer

    static func unredirected(_ request: URLRequest, session: URLSession) async throws -> Answer {
        try await bytes(for: request, session: session, redirect: { _ in nil })
    }

    private final class Replayed: HTTPChunks {
        private let start: Locked<Data>
        private let rest: any HTTPChunks

        init(_ start: Data, then rest: any HTTPChunks) {
            self.start = Locked(initialState: start)
            self.rest = rest
        }

        func next() async throws -> Data? {
            let first = start.withLock { start in
                defer { start = Data() }
                return start
            }
            return first.isEmpty ? try await rest.next() : first
        }

        func cancel() { rest.cancel() }
    }
}

extension HTTPStream.Body {
    func data(upTo limit: Int) async throws -> Data? {
        var data = Data()
        while let chunk = try await reader.next() {
            data.append(chunk)
            guard data.count <= limit else {
                cancel()
                return nil
            }
        }
        return data
    }

    func replaying(_ limit: Int) async -> (body: HTTPStream.Body, start: Data) {
        var start = Data()
        while start.count <= limit, let chunk = try? await reader.next() { start.append(chunk) }
        return (HTTPStream.Body(reader: HTTPStream.Replayed(start, then: reader)), start)
    }
}

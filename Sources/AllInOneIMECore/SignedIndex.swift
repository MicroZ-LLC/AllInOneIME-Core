import Foundation
#if canImport(FoundationNetworking)
import FoundationNetworking
#endif

protocol SignedIndexEntry {
    var url: String { get }
    var sha256: String { get }
    var size: Int64 { get }
}

extension LanguagePackIndex.Entry: SignedIndexEntry {}
extension CodingPackIndex.Entry: SignedIndexEntry {}

struct SignedIndex<Index: Decodable>: Sendable {
    var name: String
    var schema: Int
    var baseURL: URL
    var configuration: URLSessionConfiguration
    var allowsLocalHTTP: Bool

    func fetch(publicKey: Data) async throws -> Index {
        let index = try await get(name, limit: LanguagePackLibrary.maxIndexBytes)
        let signature: Data
        do {
            signature = try await get(name + ".sig", limit: 4096)
        } catch LanguagePackError.http(status: 404, _) {
            throw LanguagePackError.missingSignature
        }
        return try Self.verify(index, signature: signature, publicKey: publicKey, schema: schema)
    }

    static func verify(_ data: Data, signature: Data, publicKey: Data, schema: Int) throws -> Index {
        do {
            try PluginLibrary.checkSignature(data, signature: signature, publicKey: publicKey)
        } catch let error as PluginLibraryError {
            throw LanguagePackError(error)
        }
        guard let found = try? JSONDecoder().decode(IndexSchema.self, from: data).schema else { throw LanguagePackError.malformedIndex }
        guard found == schema else { throw LanguagePackError.unsupportedSchema(found) }
        guard let index = try? JSONDecoder().decode(Index.self, from: data) else { throw LanguagePackError.malformedIndex }
        return index
    }

    func fileURL(of entry: some SignedIndexEntry, maxSize: Int64 = .max) throws -> URL {
        guard entry.sha256.count == 64, entry.sha256.allSatisfy(\.isHexDigit) else { throw LanguagePackError.invalidEntry("sha256") }
        guard entry.size > 0, entry.size <= maxSize else { throw LanguagePackError.invalidEntry("size") }
        guard let url = URL(string: entry.url, relativeTo: baseURL)?.absoluteURL, isAllowed(url) else {
            throw LanguagePackError.invalidEntry(entry.url)
        }
        return url
    }

    func isAllowed(_ url: URL) -> Bool {
        switch url.scheme?.lowercased() {
        case "https": return true
        case "http": return allowsLocalHTTP && LanguagePackLibrary.isLocal(url)
        default: return false
        }
    }

    private struct IndexSchema: Decodable { var schema: Int }

    private func get(_ path: String, limit: Int) async throws -> Data {
        let url = baseURL.appendingPathComponent(path)
        guard isAllowed(url) else { throw LanguagePackError.unreachable(url.absoluteString) }
        let session = URLSession(configuration: configuration)
        defer { session.finishTasksAndInvalidate() }
        let data: Data, response: URLResponse
        do {
            (data, response) = try await HTTPStream.data(for: URLRequest(url: url), session: session)
        } catch {
            throw LanguagePackError.unreachable(url.host ?? url.absoluteString)
        }
        let status = (response as? HTTPURLResponse)?.statusCode ?? 0
        guard status == 200 else { throw LanguagePackError.http(status: status, file: path) }
        guard data.count <= limit else { throw LanguagePackError.tooLarge(path) }
        return data
    }
}

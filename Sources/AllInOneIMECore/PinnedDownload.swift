import Foundation
#if canImport(FoundationNetworking)
import FoundationNetworking
#endif

public struct PinnedDownload: Sendable {
    public enum Failure: Error, Equatable, Sendable {
        case cancelled
        case unreachable
        case refused(status: Int)
        case altered
        case disk
    }

    public var url: URL
    public var bytes: Int64
    public var sha256: String
    public var allowsLocalHTTP = false

    public init(url: URL, bytes: Int64, sha256: String) {
        (self.url, self.bytes, self.sha256) = (url, bytes, sha256.lowercased())
    }

    public func run(
        to file: URL, configuration: URLSessionConfiguration = .ephemeral, progress: @escaping @Sendable (Double) -> Void
    ) async throws {
        let (files, part) = (FileManager.default, file.appendingPathExtension("part-" + UUID().uuidString.prefix(8)))
        do {
            let hash = try await Download.run(
                url, to: part, expectedSize: bytes, configuration: configuration, allowsLocalHTTP: allowsLocalHTTP, progress: progress)
            guard hash == sha256 else { throw Failure.altered }
            try put(part, at: file)
        } catch {
            try? files.removeItem(at: part)
            throw Self.failure(error)
        }
    }

    private func put(_ part: URL, at file: URL) throws {
        let (files, old) = (FileManager.default, part.appendingPathExtension("old"))
        let isThere = (try? files.attributesOfItem(atPath: file.path)[.type] as? FileAttributeType) == .typeRegular
        do {
            if isThere { try files.moveItem(at: file, to: old) }
            do { try files.moveItem(at: part, to: file) } catch {
                if isThere { try files.moveItem(at: old, to: file) }
                throw error
            }
        } catch { throw Failure.disk }
        if isThere { try? files.removeItem(at: old) }
    }

    private static func failure(_ error: Error) -> Failure {
        if Task.isCancelled { return .cancelled }
        switch error {
        case let failure as Failure: return failure
        case let LanguagePackError.http(status, _): return .refused(status: status)
        case LanguagePackError.cancelled: return .cancelled
        case LanguagePackError.hashMismatch, LanguagePackError.tooLarge: return .altered
        case LanguagePackError.unpack: return .disk
        default: return .unreachable
        }
    }
}

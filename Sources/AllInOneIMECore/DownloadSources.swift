import Foundation
#if canImport(FoundationNetworking)
import FoundationNetworking
#endif

struct DownloadPace: Sendable, Equatable {
    var firstBytes: TimeInterval
    var window: TimeInterval
    var bytesPerSecond: Int64

    static let brisk = DownloadPace(firstBytes: 6, window: 10, bytesPerSecond: 100_000)

    var bytesPerWindow: Int64 { Int64(window * Double(bytesPerSecond)) }
}

struct DownloadSources: Sendable {
    static let site = "allinoneime.com"
    static let siteFolder = "/download/"
    static let mirroredRepositories: Set<String> = ["AllInOneIME", "AllInOneIME-releases", "AllInOneIME-languages"]

    var urls: [URL]
    var pace: DownloadPace

    init(urls: [URL], pace: DownloadPace = .brisk) {
        self.urls = urls
        self.pace = pace
    }

    init(listed url: URL, pace: DownloadPace = .brisk) {
        self.init(urls: [url] + [Self.copyOnSite(of: url)].compactMap { $0 }, pace: pace)
    }

    static func copyOnSite(of url: URL) -> URL? {
        guard url.scheme?.lowercased() == "https", url.host?.lowercased() == "github.com" else { return nil }
        let parts = url.path.split(separator: "/", omittingEmptySubsequences: false).dropFirst().map(String.init)
        guard parts.count == 6, parts[0] == "MicroZ-LLC", mirroredRepositories.contains(parts[1]),
            parts[2] == "releases", parts[3] == "download", let file = parts.last, isPlainFileName(file)
        else { return nil }
        return URL(string: "https://\(site)\(siteFolder)\(file)")
    }

    private static func isPlainFileName(_ name: String) -> Bool {
        !name.isEmpty && !name.hasPrefix(".")
            && name.allSatisfy { $0.isASCII && ($0.isLetter || $0.isNumber || "._-".contains($0)) }
    }

    func download(
        to file: URL, expectedSize: Int64, configuration: URLSessionConfiguration, allowsLocalHTTP: Bool,
        allowsRedirect: (@Sendable (URL) -> Bool)? = nil,
        check: @Sendable (_ sha256: String) throws -> Void,
        progress: @escaping @Sendable (Double) -> Void
    ) async throws {
        var failures: [Int: Error] = [:]

        func fetch(_ index: Int, pace: DownloadPace?, continues: Bool) async throws {
            do {
                try check(
                    await Download.run(
                        urls[index], to: file, expectedSize: expectedSize, configuration: configuration,
                        allowsLocalHTTP: allowsLocalHTTP, allowsRedirect: allowsRedirect, pace: pace,
                        continues: continues, progress: progress))
            } catch  where Self.saysTheBytesAreWrong(error) {
                try? FileManager.default.removeItem(at: file)
                throw DownloadNotContinued(cause: error)
            }
        }

        func attempt(_ index: Int, pace: DownloadPace?) async throws {
            if PartialDownload.canContinue(file) {
                do { return try await fetch(index, pace: pace, continues: true) } catch is DownloadNotContinued {
                    if Task.isCancelled { throw LanguagePackError.cancelled }
                }
            }
            do { try await fetch(index, pace: pace, continues: false) } catch let error as DownloadNotContinued {
                throw error.cause ?? error
            }
        }

        func gets(_ index: Int, pace: DownloadPace?) async throws -> Bool {
            do {
                try await attempt(index, pace: pace)
                return true
            } catch {
                if Task.isCancelled { throw LanguagePackError.cancelled }
                if Self.endsTheDownload(error) { throw error }
                failures[index] = error
                return false
            }
        }

        try? FileManager.default.removeItem(at: file)
        guard urls.count > 1 else { return try await attempt(0, pace: nil) }
        for index in urls.indices where try await gets(index, pace: pace) { return }
        let slow = failures.compactMapValues { ($0 as? DownloadTooSlow)?.received }.sorted { ($0.value, $0.key) > ($1.value, $1.key) }
        for (index, _) in slow where try await gets(index, pace: nil) { return }
        throw failures[0] ?? LanguagePackError.unreachable(urls[0].host ?? "")
    }

    private static func saysTheBytesAreWrong(_ error: Error) -> Bool {
        switch error {
        case is DownloadTooSlow, is DownloadNotContinued, is CancellationError: return false
        case LanguagePackError.hashMismatch, LanguagePackError.tooLarge: return true
        default: return !(error is LanguagePackError)
        }
    }

    private static func endsTheDownload(_ error: Error) -> Bool {
        switch error as? LanguagePackError {
        case .cancelled, .unpack: return true
        default: return false
        }
    }
}

struct DownloadTooSlow: Error {
    var received: Int64
}

struct DownloadNotContinued: Error {
    var cause: Error?
}

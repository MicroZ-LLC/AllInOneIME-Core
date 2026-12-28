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
        let furthest = Locked(initialState: [Int: Double]())
        var failures: [Int: Error] = [:]

        func attempt(_ index: Int, pace: DownloadPace?) async throws {
            let hash = try await Download.run(
                urls[index], to: file, expectedSize: expectedSize, configuration: configuration,
                allowsLocalHTTP: allowsLocalHTTP, allowsRedirect: allowsRedirect, pace: pace
            ) { share in
                furthest.withLock { $0[index] = max($0[index] ?? 0, share) }
                progress(share)
            }
            try check(hash)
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

        guard urls.count > 1 else { return try await attempt(0, pace: nil) }
        for index in urls.indices where try await gets(index, pace: pace) { return }
        let shares = furthest.withLock { $0 }
        let slow = failures.filter { $0.value is DownloadTooSlow }.keys.sorted { (shares[$0] ?? 0, $0) > (shares[$1] ?? 0, $1) }
        for index in slow where try await gets(index, pace: nil) { return }
        throw failures[0] ?? LanguagePackError.unreachable(urls[0].host ?? "")
    }

    private static func endsTheDownload(_ error: Error) -> Bool {
        switch error as? LanguagePackError {
        case .cancelled, .unpack: return true
        default: return false
        }
    }
}

struct DownloadTooSlow: Error {
    var host: String
}

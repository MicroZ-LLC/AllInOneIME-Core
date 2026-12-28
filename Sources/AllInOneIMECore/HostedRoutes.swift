import AllInOneIMEText
import Foundation

public struct HostedRoutes: Equatable, Sendable {
    public static let builtIn = HostedRoutes(origins: [HostedService.baseURL, "https://jp.allinoneime.com"])
    static let schema = 1
    static let maxBytes = 16 * 1024
    static let maxRoutes = 3
    static let domain = ".allinoneime.com"

    public let origins: [String]

    private init(origins: [String]) {
        self.origins = origins
    }

    public init?(json: Data) {
        guard json.count <= Self.maxBytes, let file = try? OutsideJSON.decode(File.self, from: json), file.schema == Self.schema else {
            return nil
        }
        var origins: [String] = []
        for origin in file.routes.compactMap({ $0?.text }).compactMap(Self.origin) where !origins.contains(origin) {
            origins.append(origin)
        }
        guard !origins.isEmpty else { return nil }
        self.origins = Array(origins.prefix(Self.maxRoutes))
    }

    func next(after origin: String) -> String {
        guard let index = origins.firstIndex(of: origin) else { return origins.first ?? origin }
        return origins[(index + 1) % origins.count]
    }

    static func origin(_ entry: String) -> String? {
        let scheme = "https://"
        guard entry.utf8.allSatisfy({ $0 < 0x80 }), entry.lowercased().hasPrefix(scheme) else { return nil }
        var host = entry.lowercased().dropFirst(scheme.count)
        if host.hasSuffix("/") { host = host.dropLast() }
        let labels = host.split(separator: ".", omittingEmptySubsequences: false)
        guard labels.allSatisfy(isLabel), String(host) == HostedService.host || host.hasSuffix(domain) else { return nil }
        return scheme + host
    }

    private static func isLabel(_ label: Substring) -> Bool {
        !label.isEmpty && !label.hasPrefix("-") && !label.hasSuffix("-")
            && label.unicodeScalars.allSatisfy { ("a"..."z").contains($0) || ("0"..."9").contains($0) || $0 == "-" }
    }

    private struct File: Decodable {
        var schema: Int
        var routes: [Entry?]
    }

    private struct Entry: Decodable {
        var text: String?
        init(from decoder: Decoder) throws { text = try? decoder.singleValueContainer().decode(String.self) }
    }
}

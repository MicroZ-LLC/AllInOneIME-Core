import Foundation
#if canImport(FoundationNetworking)
import FoundationNetworking
#endif

public struct ReportMessage: Codable, Equatable, Sendable {
    public static let maxBodyLength = 20000

    public var title: String
    public var body: String

    public init(title: String, body: String) {
        self.title = Self.cut(title, to: IssueReport.maxTitleLength)
        self.body = Self.cut(body, to: Self.maxBodyLength)
    }

    private static func cut(_ text: String, to limit: Int) -> String {
        guard text.utf16.count > limit else { return text }
        var kept = String(text.prefix(limit - 1))
        while kept.utf16.count > limit - 1 { kept.removeLast(max(1, (kept.utf16.count - limit) / 8)) }
        return kept + "…"
    }
}

extension IssueReport {
    public var message: ReportMessage {
        let filled = Self.placeholders.reduce(body(lines: lines + facts)) { $0.replacingOccurrences(of: $1, with: "-") }
        return ReportMessage(title: title, body: filled)
    }
}

public enum ReportDelivery {
    public typealias Send = @Sendable (ReportMessage) async throws -> Void

    public static func send(_ message: ReportMessage, baseURL: String = HostedService.baseURL,
                            session: URLSession = .shared) async throws {
        _ = try await HostedAccount.call("/report", method: "POST", body: try JSONEncoder().encode(message), token: nil,
                                         baseURL: baseURL, session: session)
    }
}

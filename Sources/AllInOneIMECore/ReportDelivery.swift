import Foundation
#if canImport(FoundationNetworking)
import FoundationNetworking
#endif

public struct ReportMessage: Codable, Equatable, Sendable {
    public static let maxBodyLength = 20000

    public var title: String
    public var body: String
    public private(set) var written: [String] = []

    private enum CodingKeys: String, CodingKey { case title, body }

    public init(title: String, body: String, written: [String]? = nil) {
        self.title = Self.cut(title, to: IssueReport.maxTitleLength)
        self.body = Self.cut(body, to: Self.maxBodyLength)
        self.written = written ?? [title, body]
    }

    public static func == (one: Self, other: Self) -> Bool { one.title == other.title && one.body == other.body }

    private static func cut(_ text: String, to limit: Int) -> String {
        guard text.utf16.count > limit else { return text }
        var end = text.utf16.index(text.startIndex, offsetBy: limit - 1)
        while String.Index(end, within: text.unicodeScalars) == nil { end = text.utf16.index(before: end) }
        return text[..<end] + "…"
    }
}

extension IssueReport {
    public var message: ReportMessage {
        let filled = Self.placeholders.reduce(body(lines: lines + facts)) { $0.replacingOccurrences(of: $1, with: "-") }
        return ReportMessage(title: title, body: filled, written: [title, sentence, written ?? ""])
    }
}

public enum ReportOutcome: Equatable, Sendable {
    case sent
    case notSent
    case tooManyToday
}

public enum ReportDelivery {
    public typealias Send = @Sendable (ReportMessage) async throws -> Void

    public static func send(
        _ message: ReportMessage, baseURL: String = HostedService.baseURL,
        session: URLSession = .shared
    ) async throws {
        _ = try await HostedAccount.call(
            "/report", method: "POST", body: try JSONEncoder().encode(message), token: nil,
            baseURL: baseURL, session: session)
    }

    public static func deliver(_ report: IssueReport, keepingUnsentIn unsent: UnsentReport, with send: Send) async -> ReportOutcome {
        let outcome = await outcome(of: report.message, with: send)
        if outcome == .sent {
            unsent.drop(report)
        } else {
            unsent.keep(report)
        }
        return outcome
    }

    public static func outcome(of message: ReportMessage, with send: Send) async -> ReportOutcome {
        do {
            try await send(message)
            return .sent
        } catch let ProviderError.http(_, status, _, _) where status == 429 {
            return .tooManyToday
        } catch ProviderError.quotaExhausted {
            return .tooManyToday
        } catch {
            return .notSent
        }
    }
}

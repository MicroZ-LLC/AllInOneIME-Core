import Foundation

public enum LinkTemplate {
    public static let placeholder = CustomCommand.placeholder

    public static let maxInputLength = 4000

    public enum Problem: Equatable, Sendable {
        case empty
        case notHTTPS
        case placeholderCount
        case placeholderNotInQuery
        case invalid

        public var description: String {
            switch self {
            case .empty: return "no url"
            case .notHTTPS: return "the url must start with https://"
            case .placeholderCount: return "the url must contain {input} exactly once"
            case .placeholderNotInQuery: return "{input} must be in the url's query (after ? or #)"
            case .invalid: return "invalid url"
            }
        }
    }

    public static func problem(_ template: String?) -> Problem? {
        guard let template = template?.trimmingCharacters(in: .whitespaces), !template.isEmpty else { return .empty }
        guard template.lowercased().hasPrefix("https://") else { return .notHTTPS }
        let pieces = template.components(separatedBy: placeholder)
        guard pieces.count == 2 else { return .placeholderCount }
        let before = pieces[0]
        guard before.contains("?") || before.contains("#") else { return .placeholderNotInQuery }
        guard let url = URL(string: pieces.joined()), let host = url.host, !host.isEmpty else { return .invalid }
        return nil
    }

    public static func host(_ template: String?) -> String? {
        guard let template, problem(template) == nil else { return nil }
        return URL(string: template.trimmingCharacters(in: .whitespaces).replacingOccurrences(of: placeholder, with: ""))?.host
    }

    static let unreserved = CharacterSet(charactersIn: "ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789-._~")

    public static func encode(_ text: String) -> String {
        text.addingPercentEncoding(withAllowedCharacters: unreserved) ?? ""
    }

    public static func url(_ template: String, input: String) -> URL? {
        guard problem(template) == nil else { return nil }
        let address = template.trimmingCharacters(in: .whitespaces).replacingOccurrences(of: placeholder, with: encode(input))
        return URL(string: address)
    }

    public static func passThrough(_ text: String) -> AsyncThrowingStream<ConversionUpdate, Error> {
        AsyncThrowingStream { continuation in
            continuation.yield(
                ConversionUpdate(
                    result: ConversionResult(versions: [CandidateLine(text)]), rawText: text,
                    isFinal: true, elapsed: 0, firstTokenLatency: nil, fromCache: false))
            continuation.finish()
        }
    }
}

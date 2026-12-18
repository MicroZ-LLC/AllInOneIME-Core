import Foundation

/// The credentials a request carries (an HTTP provider's key, `HTTPProviders.secret`; Bedrock's access key ID and session
/// token; Notion's token), kept out of every text a server's error brings back: its type, code, status, title and
/// message, each read as it was decoded, so an escape in the JSON (`sk-…`, `\/`) can't hide a key, and a part of
/// one (a long key's last characters) is caught too. Every run of `least` characters or more that is in a credential is
/// masked ("***", as `HTTPProviders.hiding` writes the whole key); so a type or code that held one is `other` in the
/// diagnostics (`InputSession.closedSet`: `*` is none of its characters), and the notice never shows it.
/// Each client masks the errors it throws with the credentials of its request: `SSEStream.events`, `WholeAnswer.events`,
/// `BedrockClient.converseStream`, `HostedAccount.call`, `NotionAPI.error`.
struct CredentialMask: Sendable {
    /// The least run masked: `HTTPProviders.secret`'s least key (a shorter one would mask parts of words).
    static let least = 8

    /// Every run of `least` characters of each credential.
    private let pieces: Set<String>

    init(_ credentials: String?...) {
        var pieces = Set<String>()
        for credential in credentials.compactMap({ $0 }) {
            let characters = Array(credential)
            guard characters.count >= Self.least else { continue }
            for start in 0...(characters.count - Self.least) {
                pieces.insert(String(characters[start..<(start + Self.least)]))
            }
        }
        self.pieces = pieces
    }

    /// `text` with every run it shares with a credential (`least` characters or more) as "***"; itself when it has none.
    func masked(_ text: String) -> String {
        guard !pieces.isEmpty else { return text }
        let characters = Array(text)
        guard characters.count >= Self.least else { return text }
        var covered = [Bool](repeating: false, count: characters.count)
        for start in 0...(characters.count - Self.least)
        where pieces.contains(String(characters[start..<(start + Self.least)])) {
            for index in start..<(start + Self.least) { covered[index] = true }
        }
        guard covered.contains(true) else { return text }
        var result = ""
        for (index, character) in characters.enumerated() {
            if !covered[index] {
                result.append(character)
            } else if index == 0 || !covered[index - 1] {
                result += "***"
            }
        }
        return result
    }

    /// `error` with what the server said masked (`masked`): a provider's or Bedrock's error, and the problem a stream that
    /// went unanswered had (`UnansweredStream`). Any other error carries no server text and is itself.
    func hiding(_ error: Error) -> Error {
        guard !pieces.isEmpty else { return error }
        switch error {
        case let error as ProviderError: return hiding(error)
        case let error as BedrockError: return hiding(error)
        case let error as UnansweredStream: return UnansweredStream(problem: error.problem.map(hiding))
        default: return error
        }
    }

    func hiding(_ error: ProviderError) -> ProviderError {
        switch error {
        case let .http(provider, status, type, message):
            return .http(provider: provider, status: status, type: type.map(masked), message: masked(message))
        case let .stream(provider, type, message):
            return .stream(provider: provider, type: masked(type), message: masked(message))
        case let .invalidResponse(provider, detail): return .invalidResponse(provider, masked(detail))
        default: return error
        }
    }

    func hiding(_ error: BedrockError) -> BedrockError {
        switch error {
        case let .http(status, type, message): return .http(status: status, type: type.map(masked), message: masked(message))
        case let .stream(type, message): return .stream(type: masked(type), message: masked(message))
        case let .invalidResponse(detail): return .invalidResponse(masked(detail))
        default: return error
        }
    }
}

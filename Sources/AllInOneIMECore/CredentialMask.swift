import Foundation

/// The credentials a request carries (an HTTP provider's key, `HTTPProviders.secret`; Bedrock's access key ID and
/// session token; Notion's token; the hosted service's session token, and the ID token /login sends), kept out of every
/// text a server's error brings back: its type, code, status, title and message, each read as it was decoded, and what
/// a notice shows as it came read with its JSON escapes undone, so an escape in the JSON (`sk-…`, `\/`) can't hide a
/// key, and a part of one (a long key's last characters) is caught too. Every run of `least` characters or more that is
/// in a credential is masked ("***", as `HTTPProviders.hiding` writes the whole key); so a type or code that held one
/// is `other` in the diagnostics (`InputSession.closedSet`: `*` is none of its characters), and the notice never shows
/// it. Each client masks the errors it throws with the credentials of its request: `SSEStream.events`,
/// `WholeAnswer.events`, `BedrockClient.converseStream`, `HostedAccount.call`, `NotionAPI.error`.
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
    /// Read as it is written, and with its JSON escapes undone (`unescaped`): what a notice shows as it came (an
    /// answer with no message where its client reads one: the raw body or event, capped) may hold a key escaped, and
    /// reading it back is all it takes. A run read from escapes is masked where it is written, the rest as it was.
    func masked(_ text: String) -> String {
        guard !pieces.isEmpty else { return text }
        let characters = Array(text)
        guard characters.count >= Self.least else { return text }
        var covered = [Bool](repeating: false, count: characters.count)
        cover(characters.indices.map { (characters[$0], $0..<($0 + 1)) }, in: &covered)
        if let unescaped = Self.unescaped(characters) { cover(unescaped, in: &covered) }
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

    /// A text as it is read: each character, with the range of the characters it is written with (more than one for an
    /// escape).
    private typealias Reading = [(character: Character, from: Range<Int>)]

    /// Marks in `covered` what each run of `reading` that is in a credential is written with.
    private func cover(_ reading: Reading, in covered: inout [Bool]) {
        guard reading.count >= Self.least else { return }
        for start in 0...(reading.count - Self.least)
        where pieces.contains(String(reading[start..<(start + Self.least)].map { $0.character })) {
            for read in reading[start..<(start + Self.least)] {
                for index in read.from { covered[index] = true }
            }
        }
    }

    /// What a JSON string may write a character as but `\uXXXX`: `\/` above all.
    private static let escapes: [Character: Character] = ["/": "/", "\"": "\"", "n": "\n", "t": "\t", "r": "\r",
                                                          "b": "\u{8}", "f": "\u{C}"]

    /// `characters` with their JSON escapes undone (`\u0073`, either case of hex, and `escapes`), wherever they are:
    /// in a raw body, or in a field a server escaped twice; nil when they have none. `\\` is read as it is, so the `\u…`
    /// after it is undone too: a reading only finds more to mask, never less.
    private static func unescaped(_ characters: [Character]) -> Reading? {
        guard characters.contains("\\") else { return nil }
        var reading: Reading = []
        var index = 0
        while index < characters.count {
            var read = (character: characters[index], length: 1)
            if characters[index] == "\\", index + 1 < characters.count {
                let hex = characters[(index + 2)..<min(index + 6, characters.count)]
                if characters[index + 1] == "u", hex.count == 4, hex.allSatisfy(\.isHexDigit),
                   let scalar = UInt32(String(hex), radix: 16).flatMap(Unicode.Scalar.init) {
                    read = (Character(scalar), 6)
                } else if let escaped = escapes[characters[index + 1]] {
                    read = (escaped, 2)
                }
            }
            reading.append((read.character, index..<(index + read.length)))
            index += read.length
        }
        return reading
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

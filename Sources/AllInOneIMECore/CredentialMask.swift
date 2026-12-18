import Foundation

/// The credentials a request carries (an HTTP provider's key, `HTTPProviders.secret`; Bedrock's access key ID and
/// session token; Notion's token; the hosted service's session token, and the ID token /login sends), kept out of every
/// text a server's error brings back: its type, code, status, title and message, each read as it was decoded, and what
/// a notice shows as it came read with its JSON escapes or its percent-encoding undone, or both, so an escape in the
/// JSON (`sk-…`, `\/`, `\\`) or a URL's (`%2F`) can't hide a key, and a part of one (a long key's last characters) is
/// caught too. Every run of `least` characters that is in a credential is masked, a shorter credential wherever it is
/// whole, in a longer word too, and the start of one a cap cut (`leastCut`) ("***", as `HTTPProviders.hiding` writes
/// the whole key); so a type or code that held one is `other` in the diagnostics (`InputSession.closedSet`: no code a
/// provider sends has a `*`), and the notice never shows it. Each client masks the errors it throws with the
/// credentials of its request: `SSEStream.events`, `WholeAnswer.events`, `BedrockClient.converseStream`,
/// `HostedAccount.call`, `NotionAPI.error`; once, where it hands them out (`hiding(_:)` a stream), around what decides
/// on the error as the server said it (`TemperatureSupport`, `StreamingSupport`, `ChatClient.bedrockStream`'s refresh
/// and model-region errors).
struct CredentialMask: Sendable {
    /// The run of a credential masked wherever it is, in a longer text: a part of a key this long is enough to know it
    /// by. A credential shorter than this (a local server's or a proxy's key) is masked where it is whole.
    static let least = 8

    /// The start of a credential masked where a cap cut the text after it (`BedrockClient.capped` ends it with "…"):
    /// shorter than `least`, so no run of `pieces`, but still the start of the key.
    static let leastCut = 4

    /// Every run of `least` characters of each credential, and each shorter credential whole.
    private let pieces: Set<String>
    /// The lengths of `pieces`, shortest first.
    private let lengths: [Int]
    /// Each credential's starts from `leastCut` characters up to the shorter of `least` and its whole: what a cap leaves
    /// of it that `pieces` doesn't find.
    private let starts: Set<String>

    /// `credentials` of any length; nil and empty ones are none.
    init(_ credentials: String?...) {
        var pieces = Set<String>(), lengths = Set<Int>(), starts = Set<String>()
        for credential in credentials.compactMap({ $0 }) where !credential.isEmpty {
            let characters = Array(credential)
            let length = min(characters.count, Self.least)
            lengths.insert(length)
            for start in 0...(characters.count - length) {
                pieces.insert(String(characters[start..<(start + length)]))
            }
            for end in Self.leastCut..<max(length, Self.leastCut) { starts.insert(String(characters[..<end])) }
        }
        self.pieces = pieces
        self.lengths = lengths.sorted()
        self.starts = starts
    }

    /// `text` with every run it shares with a credential (`least` characters, or a shorter credential whole) as "***";
    /// itself when it has none. Read as it is written, with its JSON escapes undone, with its percent-encoding undone,
    /// and with both (`readings`): what a notice shows as it came (an answer with no message where its client reads
    /// one: the raw body or event, capped) may hold a key escaped, and a server may echo a key as a URL writes it;
    /// reading it back is all it takes. A run read from escapes is masked where it is written, the rest as it was (its
    /// other escapes and percent-encoding too).
    func masked(_ text: String) -> String {
        guard let shortest = lengths.first else { return text }
        let characters = Array(text)
        guard characters.count >= shortest else { return text }
        var covered = [Bool](repeating: false, count: characters.count)
        let written: Reading = characters.indices.map { (characters[$0], $0..<($0 + 1)) }
        for reading in [written] + Self.readings(written) { cover(reading, in: &covered) }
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

    /// Marks in `covered` what each run of `reading` that is in a credential is written with, and the start of one a cap
    /// cut (`starts`, just before the "…" the cap ends the text with).
    private func cover(_ reading: Reading, in covered: inout [Bool]) {
        for length in lengths where reading.count >= length {
            for start in 0...(reading.count - length)
            where pieces.contains(String(reading[start..<(start + length)].map { $0.character })) {
                for read in reading[start..<(start + length)] {
                    for index in read.from { covered[index] = true }
                }
            }
        }
        guard reading.last?.character == "…" else { return }
        let end = reading.count - 1
        for length in Self.leastCut..<Self.least where end >= length
        && starts.contains(String(reading[(end - length)..<end].map { $0.character })) {
            for read in reading[(end - length)..<end] {
                for index in read.from { covered[index] = true }
            }
        }
    }

    /// What a JSON string may write a character as but `\uXXXX`: `\/` above all.
    private static let escapes: [Character: Character] = ["/": "/", "\"": "\"", "n": "\n", "t": "\t", "r": "\r",
                                                          "b": "\u{8}", "f": "\u{C}"]
    /// `escapes`, and `\\` as one backslash: as JSON reads a string.
    private static let jsonEscapes = escapes.merging(["\\": "\\"]) { $1 }

    /// The ways a text as it is `written` may be read back: with its JSON escapes undone (`\u0073`, either case of
    /// hex, and `escapes`) wherever they are, in a raw body or in a field a server escaped twice, `\\` read as it is
    /// (so the `\u…` after it is undone too) and, left to right as JSON reads it, as one backslash (so a key with a
    /// backslash in it, which JSON writes doubled, is read back); with its percent-encoding undone (`%2F`, either case
    /// of hex); and with both, in either order (a key percent-encoded in a JSON string that escapes its `%`,
    /// `\u00252F`, or every character; a key JSON-escaped, then percent-encoded, `%5C%2F`). A reading only finds more
    /// to mask, never less.
    private static func readings(_ written: Reading) -> [Reading] {
        let json = unescapings(written), percent = percentDecodings(written)
        return json + percent + json.flatMap(percentDecodings) + percent.flatMap(unescapings)
    }

    /// `reading` with its JSON escapes undone, both ways (`escapes`, `jsonEscapes`); none without a backslash.
    private static func unescapings(_ reading: Reading) -> [Reading] {
        guard reading.contains(where: { $0.character == "\\" }) else { return [] }
        return [escapes, jsonEscapes].map { table in Self.reading(reading) { unescaped($0, at: $1, escapes: table) } }
    }

    /// `reading` with its percent-encoding undone; none without a `%`.
    private static func percentDecodings(_ reading: Reading) -> [Reading] {
        guard reading.contains(where: { $0.character == "%" }) else { return [] }
        return [Self.reading(reading, percentDecoded)]
    }

    /// `reading` read again left to right: what `read` reads at an index of its characters (a character, and how many
    /// of them it is written with) in place of those, written with all they are written with; any other as it is.
    private static func reading(_ reading: Reading, _ read: ([Character], Int) -> (Character, Int)?) -> Reading {
        let characters = reading.map(\.character)
        var result: Reading = []
        var index = 0
        while index < characters.count {
            let (character, length) = read(characters, index) ?? (characters[index], 1)
            result.append((character, reading[index].from.lowerBound..<reading[index + length - 1].from.upperBound))
            index += length
        }
        return result
    }

    /// The JSON escape at `index` (`\uXXXX`, or one of `escapes`) read; nil for none.
    private static func unescaped(_ characters: [Character], at index: Int, escapes: [Character: Character]) -> (Character, Int)? {
        guard characters[index] == "\\", index + 1 < characters.count else { return nil }
        let hex = characters[(index + 2)..<min(index + 6, characters.count)]
        if characters[index + 1] == "u", hex.count == 4, hex.allSatisfy(\.isHexDigit),
           let scalar = UInt32(String(hex), radix: 16).flatMap(Unicode.Scalar.init) {
            return (Character(scalar), 6)
        }
        return escapes[characters[index + 1]].map { ($0, 2) }
    }

    /// The percent-encoded ASCII character at `index` (`%2F`, `%2f`) read; nil for none. A credential is ASCII (it is
    /// sent in a header), so a byte above it is left as it is written.
    private static func percentDecoded(_ characters: [Character], at index: Int) -> (Character, Int)? {
        guard characters[index] == "%", index + 2 < characters.count,
              characters[index + 1].isHexDigit, characters[index + 2].isHexDigit,
              let byte = UInt8(String(characters[(index + 1)...(index + 2)]), radix: 16), byte < 0x80 else { return nil }
        return (Character(Unicode.Scalar(byte)), 3)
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

    /// `stream`, the error it ends with masked (`hiding`): where a client hands out a stream whose own requests' errors
    /// were read as the server said them (`TemperatureSupport` and `StreamingSupport` decide on them inside).
    func hiding<Element: Sendable>(_ stream: AsyncThrowingStream<Element, Error>) -> AsyncThrowingStream<Element, Error> {
        guard !pieces.isEmpty else { return stream }
        return taskStream(hiding: self) { continuation in
            for try await element in stream { continuation.yield(element) }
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

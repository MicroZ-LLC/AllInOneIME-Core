import Foundation

struct CredentialMask: Sendable {
    static let least = 8

    @TaskLocal static var capsLater = false

    private let pieces: Set<String>
    private let lengths: [Int]

    init(_ credentials: String?...) {
        var pieces = Set<String>(), lengths = Set<Int>()
        for credential in credentials.compactMap({ $0 }) where !credential.isEmpty {
            let characters = Array(credential)
            let length = min(characters.count, Self.least)
            lengths.insert(length)
            for start in 0...(characters.count - length) {
                pieces.insert(String(characters[start..<(start + length)]))
            }
        }
        self.pieces = pieces
        self.lengths = lengths.sorted()
    }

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

    private typealias Reading = [(character: Character, from: Range<Int>)]

    private func cover(_ reading: Reading, in covered: inout [Bool]) {
        for length in lengths where reading.count >= length {
            for start in 0...(reading.count - length)
            where pieces.contains(String(reading[start..<(start + length)].map { $0.character })) {
                for read in reading[start..<(start + length)] {
                    for index in read.from { covered[index] = true }
                }
            }
        }
    }

    private static let escapes: [Character: Character] = ["/": "/", "\"": "\"", "n": "\n", "t": "\t", "r": "\r",
                                                          "b": "\u{8}", "f": "\u{C}"]
    private static let jsonEscapes = escapes.merging(["\\": "\\"]) { $1 }

    private static func readings(_ written: Reading) -> [Reading] {
        let json = unescapings(written), percent = percentDecodings(written)
        return json + percent + json.flatMap(percentDecodings) + percent.flatMap(unescapings)
    }

    private static func unescapings(_ reading: Reading) -> [Reading] {
        guard reading.contains(where: { $0.character == "\\" }) else { return [] }
        return [escapes, jsonEscapes].map { table in Self.reading(reading) { unescaped($0, at: $1, escapes: table) } }
    }

    private static func percentDecodings(_ reading: Reading) -> [Reading] {
        guard reading.contains(where: { $0.character == "%" }) else { return [] }
        return [Self.reading(reading, percentDecoded)]
    }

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

    private static func unescaped(_ characters: [Character], at index: Int, escapes: [Character: Character]) -> (Character, Int)? {
        guard characters[index] == "\\", index + 1 < characters.count else { return nil }
        let hex = characters[(index + 2)..<min(index + 6, characters.count)]
        if characters[index + 1] == "u", hex.count == 4, hex.allSatisfy(\.isHexDigit),
           let scalar = UInt32(String(hex), radix: 16).flatMap(Unicode.Scalar.init) {
            return (Character(scalar), 6)
        }
        return escapes[characters[index + 1]].map { ($0, 2) }
    }

    private static func percentDecoded(_ characters: [Character], at index: Int) -> (Character, Int)? {
        guard characters[index] == "%", index + 2 < characters.count,
              characters[index + 1].isHexDigit, characters[index + 2].isHexDigit,
              let byte = UInt8(String(characters[(index + 1)...(index + 2)]), radix: 16), byte < 0x80 else { return nil }
        return (Character(Unicode.Scalar(byte)), 3)
    }

    func hiding(_ error: Error) -> Error {
        switch error {
        case let error as ProviderError: return hiding(error)
        case let error as BedrockError: return hiding(error)
        case let error as UnansweredStream: return UnansweredStream(problem: error.problem.map(hiding))
        default: return error
        }
    }

    func hiding<Element: Sendable>(_ stream: AsyncThrowingStream<Element, Error>) -> AsyncThrowingStream<Element, Error> {
        taskStream(hiding: self) { continuation in
            for try await element in stream { continuation.yield(element) }
        }
    }

    func hiding(_ error: ProviderError) -> ProviderError {
        switch error {
        case let .http(provider, status, type, message):
            return .http(provider: provider, status: status, type: type.map { shown($0, 100) }, message: shown(message))
        case let .stream(provider, type, message):
            return .stream(provider: provider, type: shown(type, 100), message: shown(message))
        case let .invalidResponse(provider, detail): return .invalidResponse(provider, shown(detail, 200))
        default: return error
        }
    }

    func hiding(_ error: BedrockError) -> BedrockError {
        switch error {
        case let .http(status, type, message):
            return .http(status: status, type: type.map { shown($0, 100) }, message: shown(message))
        case let .stream(type, message): return .stream(type: shown(type, 100), message: shown(message))
        case let .invalidResponse(detail): return .invalidResponse(shown(detail, 200))
        default: return error
        }
    }

    private func shown(_ text: String, _ limit: Int = 300) -> String { BedrockClient.cut(masked(text), limit) }
}

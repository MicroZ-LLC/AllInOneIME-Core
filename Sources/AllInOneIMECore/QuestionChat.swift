import Foundation

public enum QuestionChat {
    public struct Round: Codable, Equatable, Sendable {
        public var question: String
        public var answer: String
        public var versions: [String]

        public init(question: String, answer: String, versions: [String] = []) {
            self.question = question
            self.answer = answer
            self.versions = versions
        }

        public init(question: String, written text: String, complete: Bool = true) {
            let (answer, versions) = Drafts.parse(text, complete: complete)
            self.init(question: question, answer: answer, versions: versions)
        }

        public var written: String { Drafts.text(answer, versions: versions) }

        private enum CodingKeys: String, CodingKey { case question, answer, versions }

        public init(from decoder: Decoder) throws {
            let c = try decoder.container(keyedBy: CodingKeys.self)
            self.init(
                question: try c.decode(String.self, forKey: .question), answer: try c.decode(String.self, forKey: .answer),
                versions: try c.decodeIfPresent([String].self, forKey: .versions) ?? [])
        }

        public func encode(to encoder: Encoder) throws {
            var c = encoder.container(keyedBy: CodingKeys.self)
            try c.encode(question, forKey: .question)
            try c.encode(answer, forKey: .answer)
            if !versions.isEmpty { try c.encode(versions, forKey: .versions) }
        }
    }

    public static let maxFollowUpLength = 2000

    public static func rounds(first: String, turns: [Refinement.Turn], latest: String?) -> [Round] {
        let questions = [first] + turns.map(\.instruction)
        let answers = turns.map { $0.answer.versions.first?.text ?? "" } + [latest ?? ""]
        return zip(questions, answers).map { Round(question: $0, answer: $1) }
    }

    public static func shown(_ rounds: [Round], complete: Bool = true) -> [Round] {
        rounds.enumerated().map { index, round in
            guard round.versions.isEmpty else { return round }
            return Round(question: round.question, written: round.answer, complete: complete || index < rounds.count - 1)
        }
    }

    public struct Pick: Equatable, Sendable {
        public var round: Int
        public var version: Int?
        public var text: String
        public var label: String
    }

    public static func picks(_ rounds: [Round]) -> [Pick] {
        let drafted = !(rounds.last?.versions.isEmpty ?? true)
        return rounds.enumerated().flatMap { index, round -> [Pick] in
            let latest = index == rounds.count - 1
            guard !round.versions.isEmpty else {
                return [Pick(round: index, version: nil, text: round.answer, label: drafted ? "" : String(index + 1))]
            }
            return round.versions.enumerated().map { place, text in
                let label = latest ? String(place + 1) : !drafted && place == 0 ? String(index + 1) : ""
                return Pick(round: index, version: place, text: text, label: label)
            }
        }
    }

    public static func turns(_ rounds: [Round]) -> (first: String, turns: [Refinement.Turn], latest: String) {
        guard let first = rounds.first else { return ("", [], "") }
        let turns = zip(rounds, rounds.dropFirst()).map {
            Refinement.Turn(answer: ConversionResult(versions: [CandidateLine($0.written)]), instruction: $1.question)
        }
        return (first.question, turns, rounds.last?.written ?? "")
    }

    public static func request(_ rounds: [Round], question: String, config: Config, guide: String? = nil) -> ConverseRequest {
        var request = Prompt.commandRequest(.question, input: question, config: config, guide: guide)
        let earlier = rounds.flatMap {
            [ConverseRequest.Message(role: "user", text: $0.question), ConverseRequest.Message(role: "assistant", text: $0.written)]
        }
        request.messages.insert(contentsOf: earlier, at: 0)
        return request
    }

    public static func request(first: String, turns: [Refinement.Turn], config: Config, guide: String? = nil) -> ConverseRequest {
        let all = rounds(first: first, turns: turns, latest: nil)
        return request(Array(all.dropLast()), question: all.last?.question ?? first, config: config, guide: guide)
    }

    public static let version = 1

    static func turnsKey(_ turns: [Refinement.Turn]) -> String {
        "chat\(version)|" + turns.map { ($0.answer.versions.first?.text ?? "") + "\u{1F}" + $0.instruction }.joined(separator: "\u{1E}")
    }
}

import Foundation

extension WeekStats {
    static func heldCount(_ count: Int) -> Int {
        min(max(count, 0), Int(Int32.max))
    }

    struct Runs: Codable {
        var runs = 0
        var ai = 0

        init() {}

        init(from decoder: Decoder) throws {
            let container = try decoder.container(keyedBy: CodingKeys.self)
            runs = WeekStats.heldCount(try container.decode(Int.self, forKey: .runs))
            ai = WeekStats.heldCount(try container.decode(Int.self, forKey: .ai))
        }

        mutating func add(usedAI: Bool) {
            runs += 1
            if usedAI { ai += 1 }
        }

        mutating func add(_ other: Runs) {
            runs += other.runs
            ai += other.ai
        }
    }

    struct EarlierRuns: Decodable {
        var source: String
        var runs: Runs

        private enum CodingKeys: CodingKey { case source }

        init(from decoder: Decoder) throws {
            source = try decoder.container(keyedBy: CodingKeys.self).decode(String.self, forKey: .source)
            runs = try Runs(from: decoder)
        }
    }
}

import Foundation

public struct CurrencyRates: Codable, Equatable, Sendable {
    static let usedFor: TimeInterval = 7 * 86400
    static let freshFor: TimeInterval = 86400

    public var perDollar: [String: Double]
    public var fetchedAt: Date

    public init(perDollar: [String: Double], fetchedAt: Date) {
        self.perDollar = perDollar
        self.fetchedAt = fetchedAt
    }

    func isCurrent(at now: Date) -> Bool { (0...Self.usedFor).contains(now.timeIntervalSince(fetchedAt)) }

    func isFresh(at now: Date) -> Bool { (0..<Self.freshFor).contains(now.timeIntervalSince(fetchedAt)) }

    func convert(_ amount: Double, from source: String, to target: String) -> Double? {
        guard let source = perDollar[source], let target = perDollar[target], source > 0, target > 0 else { return nil }
        return amount / source * target
    }
}

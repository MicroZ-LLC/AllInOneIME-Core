import Foundation

public protocol DateDetector: Sendable {
    func dates(in text: String) -> [ReminderParser.Match]
}

public struct RulesOnlyDateDetector: DateDetector {
    public init() {}
    public func dates(in text: String) -> [ReminderParser.Match] { [] }
}

#if canImport(Darwin)
import Foundation

public struct DataDetectorDates: DateDetector {
    public init() {}

    public func dates(in text: String) -> [ReminderParser.Match] {
        guard let detector = Self.shared else { return [] }
        return detector.matches(in: text, range: NSRange(text.startIndex..., in: text)).compactMap { result in
            guard let date = result.date, let range = Range(result.range, in: text) else { return nil }
            return ReminderParser.Match(range: range, date: date)
        }
    }

    private static let shared = try? NSDataDetector(types: NSTextCheckingResult.CheckingType.date.rawValue)
}
#endif

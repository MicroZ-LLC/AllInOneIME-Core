import Foundation
import Testing
@testable import AllInOneIMECore

enum InlineAnswer079 {
    static let shanghai = "Asia/Shanghai"
    static let losAngeles = "America/Los_Angeles"
    static let newYork = "America/New_York"

    static func date(_ year: Int, _ month: Int, _ day: Int, _ hour: Int = 12, _ minute: Int = 0, in zone: String = shanghai) -> Date {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: zone)!
        return calendar.date(from: DateComponents(year: year, month: month, day: day, hour: hour, minute: minute))!
    }

    static let tuesday = date(2026, 12, 22, 17)

    static func setting(now: Date = tuesday, zone: String = shanghai, region: String = "CN", ui: String = "en",
                        writesChinese: Bool = true) -> InlineAnswer.Setting {
        InlineAnswer.Setting(now: now, timeZone: TimeZone(identifier: zone)!, region: region, interfaceLanguage: ui,
                             writesChinese: writesChinese)
    }

    static func answer(_ before: String, after: String = "", _ setting: InlineAnswer.Setting = setting()) -> InlineAnswer.Answer? {
        InlineAnswer.answer(before: before, after: after, in: setting)
    }

    static func expect(_ before: String, _ kind: InlineAnswer.Kind, _ text: String, _ setting: InlineAnswer.Setting = setting(),
                       sourceLocation: SourceLocation = #_sourceLocation) {
        let answer = answer(before, setting)
        #expect(answer?.kind == kind, "\(before.debugDescription)", sourceLocation: sourceLocation)
        #expect(answer?.text == text, "\(before.debugDescription)", sourceLocation: sourceLocation)
    }

    static func nothing(_ before: String, after: String = "", _ setting: InlineAnswer.Setting = setting(),
                        sourceLocation: SourceLocation = #_sourceLocation) {
        let answer = answer(before, after: after, setting)
        #expect(answer == nil, "\(before.debugDescription) gave \(answer?.text.debugDescription ?? "")", sourceLocation: sourceLocation)
    }

    static func nothingInAnySetting(_ before: String, sourceLocation: SourceLocation = #_sourceLocation) {
        for zone in [shanghai, newYork] {
            for (region, ui) in [("CN", "zh-Hans"), ("US", "en"), ("CN", "en")] {
                nothing(before, setting(zone: zone, region: region, ui: ui), sourceLocation: sourceLocation)
            }
        }
    }
}

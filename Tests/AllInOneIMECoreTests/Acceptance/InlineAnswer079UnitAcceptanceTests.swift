import Foundation
import Testing
@testable import AllInOneIMECore

@Suite struct InlineAnswer079UnitAcceptanceTests {
    static let us = InlineAnswer079.setting(region: "US")

    static func converts(_ before: String, to value: Double, _ units: [String], _ setting: InlineAnswer.Setting,
                         sourceLocation: SourceLocation = #_sourceLocation) {
        let answer = InlineAnswer079.answer(before, setting)
        let text = answer?.text ?? ""
        let told: Comment = "\(before) gave \(text.debugDescription)"
        #expect(answer?.kind == .unit, told, sourceLocation: sourceLocation)
        let chinese = text.hasPrefix("（") && text.hasSuffix("）")
        #expect(chinese || text.hasPrefix(" (") && text.hasSuffix(")"), told, sourceLocation: sourceLocation)
        let body = text.dropFirst(chinese ? 1 : 2).dropLast().replacingOccurrences(of: ",", with: "")
        let number = String(body.prefix { $0.isNumber || $0 == "." || $0 == "-" })
        let unit = body.dropFirst(number.count).trimmingCharacters(in: .whitespaces)
        #expect(units.contains(unit), told, sourceLocation: sourceLocation)
        let got = Double(number) ?? .nan
        #expect(abs(got - value) <= abs(value) * 0.011, told, sourceLocation: sourceLocation)
        let digits = number.filter(\.isNumber).drop { $0 == "0" }
        let significant = number.contains(".") ? digits.count : String(digits).reversed().drop { $0 == "0" }.count
        #expect(significant <= 3, told, sourceLocation: sourceLocation)
    }

    @Test func theSpecsOwnRows() {
        InlineAnswer079.expect("5 miles", .unit, " (8 km)")
        InlineAnswer079.expect("5英里", .unit, "（8 公里）")
        InlineAnswer079.expect("5 miles", .unit, "（8 公里）", InlineAnswer079.setting(ui: "zh-Hans"))
        InlineAnswer079.expect("5 miles", .unit, "（8 公里）", InlineAnswer079.setting(ui: "zh-Hant"))
        InlineAnswer079.expect("We ran 5 miles", .unit, " (8 km)", InlineAnswer079.setting(ui: "zh-Hans"))
        InlineAnswer079.expect("我跑了 5 miles", .unit, "（8 公里）")
        InlineAnswer079.expect("中文一行\n5 miles", .unit, " (8 km)")
    }

    static let english: [(String, Double, [String])] = [
        ("1 mile", 1.609344, ["km"]), ("100 miles", 160.9344, ["km"]), ("1000 miles", 1609.344, ["km"]),
        ("100 feet", 30.48, ["m"]), ("10 inches", 25.4, ["cm"]), ("1 inch", 2.54, ["cm"]), ("100 yards", 91.44, ["m"]),
        ("100 pounds", 45.359237, ["kg"]), ("10 ounces", 283.495, ["g"]), ("10 gallons", 37.854, ["L"]),
        ("60 mph", 96.56064, ["km/h"]), ("72°F", 22.2222, ["°C", "℃"]), ("72 °F", 22.2222, ["°C", "℃"]),
        ("212°F", 100, ["°C", "℃"]), ("200 sq ft", 18.580608, ["m²", "㎡", "m2", "sq m"]),
    ]

    @Test(arguments: english)
    func toMetric(_ before: String, _ value: Double, _ units: [String]) {
        for setting in [InlineAnswer079.setting(), Self.us] {
            Self.converts(before, to: value, units, setting)
        }
    }

    static let chinese: [(String, Double, [String])] = [
        ("100英里", 160.9344, ["公里", "千米"]), ("100英尺", 30.48, ["米"]), ("10英寸", 25.4, ["厘米"]),
        ("100磅", 45.359237, ["公斤", "千克"]), ("10盎司", 283.495, ["克"]), ("10加仑", 37.854, ["升"]),
        ("华氏 72 度", 22.2222, ["°C", "℃", "摄氏度"]), ("200平方英尺", 18.580608, ["平方米", "㎡", "m²"]),
        ("房间有200平方英尺", 18.580608, ["平方米", "㎡", "m²"]),
    ]

    @Test(arguments: chinese)
    func chineseNamesToMetric(_ before: String, _ value: Double, _ units: [String]) {
        Self.converts(before, to: value, units, InlineAnswer079.setting())
    }

    static let metric: [(String, Double, [String])] = [
        ("100 km", 62.1371, ["mi", "miles"]), ("10 m", 32.8084, ["ft", "feet"]), ("10 cm", 3.93701, ["in", "inches"]),
        ("10 kg", 22.0462, ["lb", "lbs", "pounds"]), ("20°C", 68, ["°F", "℉"]), ("10 L", 2.64172, ["gal", "gallons"]),
    ]

    @Test(arguments: metric)
    func metricToUSOnlyInAnEnglishLineInAUSRegion(_ before: String, _ value: Double, _ units: [String]) {
        Self.converts(before, to: value, units, Self.us)
        InlineAnswer079.nothing(before)
        InlineAnswer079.nothing("大约 " + before, Self.us)
        InlineAnswer079.nothing(before, InlineAnswer079.setting(region: "US", ui: "zh-Hans"))
    }

    @Test(arguments: [
        "5 in", "Turn it in by 5 in", "There are 5 in", "5in", "5\"", "miles", "a few miles", "five miles", "几英里",
        "英里", "磅", "5 milestones", "5 footballs", "5 poundcake", "A5 miles", "v2.0 ft", "B12 oz", "5 miles away",
        "5 miles.", "He gave me 5 pounds of advice", "华氏度", "$100", "$ 100", "¥100", "￥100", "€20", "£5", "100元",
        "100块钱", "100 dollars", "20 USD", "100 RMB", "5万元", "100%", "3 min", "5 files", "10 o'clock",
        "https://example.com/5-miles", "let ft = 5", "width: 5px",
    ])
    func nothingForOtherNumbers(_ before: String) {
        InlineAnswer079.nothingInAnySetting(before)
    }

    @Test func nothingBeforeTheEndOfALine() {
        InlineAnswer079.nothing("5 miles", after: " from here")
        InlineAnswer079.nothing("5 miles", after: " (8 km)")
    }
}

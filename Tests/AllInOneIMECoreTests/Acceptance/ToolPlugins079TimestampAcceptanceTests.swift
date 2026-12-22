import Foundation
import Testing
@testable import AllInOneIMECore

@Suite("ToolPlugins079: @timestamp", .enabled(if: Available.javaScript))
struct ToolPlugins079TimestampAcceptanceTests {
    static func local(_ seconds: Int, _ format: String) -> String {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.timeZone = .current
        formatter.dateFormat = format
        return formatter.string(from: Date(timeIntervalSince1970: TimeInterval(seconds)))
    }

    static func showsOffset(_ text: String, at seconds: Int) -> Bool {
        let offset = TimeZone.current.secondsFromGMT(for: Date(timeIntervalSince1970: TimeInterval(seconds)))
        let sign = offset < 0 ? "[-−]" : "\\+"
        let hours = abs(offset) / 3600, minutes = abs(offset) / 60 % 60
        let numeric = "\(sign)0?\(hours)" + (minutes == 0 ? "(?::?00)?" : ":?\(String(format: "%02d", minutes))")
        let zero = offset == 0 ? "|\\bUTC\\b|\\bGMT\\b|\\dZ\\b" : ""
        return text.range(of: "(?:\(numeric)\(zero))", options: .regularExpression) != nil
    }

    static let stamps: [(String, Int)] = [
        ("1798038000", 1_798_038_000), ("1798038000000", 1_798_038_000), ("1798038000123", 1_798_038_000),
        ("1798038000123456", 1_798_038_000), ("1782864000", 1_782_864_000), ("2000000000", 2_000_000_000),
        ("4102444800", 4_102_444_800), ("-1000000000", -1_000_000_000),
    ]

    @Test(arguments: stamps)
    func digitsGiveLocalTimeWithOffset(_ input: String, _ seconds: Int) throws {
        for language in [Language.english, .chinese] {
            let text = try Tool079.run("timestamp", input, language: language)
            #expect(text.contains(Self.local(seconds, "yyyy-MM-dd")), "\(text)")
            if TimeZone.current.secondsFromGMT(for: Date(timeIntervalSince1970: TimeInterval(seconds))) % 60 == 0 {
                #expect(text.contains(Self.local(seconds, "HH:mm")), "\(text)")
                #expect(Self.showsOffset(text, at: seconds), "\(text)")
            }
        }
    }

    static func now(_ input: String, scale: Double) throws {
        let before = Int(Date().timeIntervalSince1970 * scale)
        let text = try Tool079.run("timestamp", input)
        let after = Int(Date().timeIntervalSince1970 * scale)
        let value = try #require(Int(text), "\(text)")
        #expect((before...after).contains(value), "\(value) not in \(before)...\(after)")
    }

    @Test func nowInSeconds() throws { try Self.now("", scale: 1) }

    @Test(arguments: ["ms", "毫秒"])
    func nowInMilliseconds(_ input: String) throws { try Self.now(input, scale: 1000) }

    static let absolute: [(String, Int)] = [
        ("2026-12-22T15:00Z", 1_797_951_600), ("2026-12-22T15:00:30Z", 1_797_951_630),
        ("2026-12-22T15:00:00+08:00", 1_797_922_800), ("2026-12-22T15:00-05:00", 1_797_969_600),
        ("2026-12-22T15:00:00+05:30", 1_797_931_800), ("1970-01-01T00:00:00Z", 0), ("1969-12-31T23:59:59Z", -1),
        ("2028-02-29T00:00:00Z", 1_835_395_200), ("2100-01-01T00:00:00Z", 4_102_444_800),
    ]

    @Test(arguments: absolute)
    func datesWithAZoneGiveSeconds(_ input: String, _ seconds: Int) throws {
        for language in [Language.english, .chinese] {
            #expect(try Tool079.run("timestamp", input, language: language) == "\(seconds)")
        }
        #expect(try Tool079.run("timestamp", "ms " + input) == "\(seconds * 1000)")
        #expect(try Tool079.run("timestamp", "毫秒 " + input, language: .chinese) == "\(seconds * 1000)")
    }

    @Test(arguments: [(2026, 12, 22, 15, 0), (2026, 7, 15, 9, 30), (2000, 2, 29, 12, 0)])
    func datesWithoutAZoneAreLocal(_ year: Int, _ month: Int, _ day: Int, _ hour: Int, _ minute: Int) throws {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = .current
        let date = try #require(calendar.date(from: DateComponents(year: year, month: month, day: day, hour: hour, minute: minute)))
        let input = String(format: "%04d-%02d-%02d %02d:%02d", year, month, day, hour, minute)
        #expect(try Tool079.run("timestamp", input) == "\(Int(date.timeIntervalSince1970))")
    }

    @Test(arguments: ["2026-02-29", "2026-02-30 10:00", "2026-04-31", "2026-13-01", "2026-00-10", "2026-12-00", "2026-12-32",
                      "2100-02-29", "2026-12-22 25:00", "2026-12-22 15:60", "2026-02-30T00:00:00Z", "hello", "2026-12"])
    func impossibleDatesAreErrors(_ input: String) {
        Tool079.expectError("timestamp", input)
        Tool079.expectError("timestamp", input, language: .chinese)
    }
}

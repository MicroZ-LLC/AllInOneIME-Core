import Testing
@testable import AllInOneIMECore

@Suite struct InlineAnswer079TimestampAcceptanceTests {
    @Test(arguments: [
        ("1766448000", "2025-12-23 08:00"), ("1766448000000", "2025-12-23 08:00"), ("1000000000", "2001-09-09 09:46"),
        ("1999999999", "2033-05-18 11:33"), ("1999999999999", "2033-05-18 11:33"), ("1767196799", "2025-12-31 23:59"),
        ("1767196800", "2026-01-01 00:00"),
    ])
    func aTimestampInTheMacsZone(_ before: String, _ when: String) {
        InlineAnswer079.expect(before, .timestamp, " (\(when))")
        InlineAnswer079.expect("created at " + before, .timestamp, " (\(when))")
        InlineAnswer079.expect("时间戳 " + before, .timestamp, "（\(when)）")
        InlineAnswer079.expect(before, .timestamp, "（\(when)）", InlineAnswer079.setting(ui: "zh-Hans"))
    }

    @Test(arguments: [
        (InlineAnswer079.losAngeles, "1751371200", "2025-07-01 05:00"),
        ("Europe/London", "1751371200", "2025-07-01 13:00"),
        ("Europe/London", "1766448000", "2025-12-23 00:00"),
        (InlineAnswer079.losAngeles, "1766448000", "2025-12-22 16:00"),
        (InlineAnswer079.losAngeles, "1772963999", "2026-03-08 01:59"),
        (InlineAnswer079.losAngeles, "1772964000", "2026-03-08 03:00"),
    ])
    func theZonesDaylightSavingAtThatTime(_ zone: String, _ before: String, _ when: String) {
        InlineAnswer079.expect(before, .timestamp, " (\(when))", InlineAnswer079.setting(zone: zone))
    }

    @Test(arguments: [
        "999999999", "0999999999", "2000000000", "4155551234", "13800138000", "176644800", "17664480000", "176644800000",
        "17664480000000", "999999999999", "2000000000000", "+1766448000", "-1766448000", "+86 1766448000",
        "010 1766448000", "415 555 1766448000", "010-1766448000", "1766448000.5", "1.1766448000", "1,766448000",
        "id1766448000", "v1766448000", "SF1766448000", "1766448000abc", "user_1766448000", "#A1766448000",
        "https://example.com/t/1766448000", "https://example.com/?t=1766448000", "www.example.com/1766448000",
        "name@1766448000", "file-1766448000", "1766448000-1766448001",
    ])
    func nothingForOtherNumbers(_ before: String) {
        InlineAnswer079.nothingInAnySetting(before)
    }

    @Test func nothingBeforeTheEndOfALine() {
        InlineAnswer079.nothing("1766448000", after: "123")
        InlineAnswer079.nothing("1766448000", after: " is the time")
    }
}

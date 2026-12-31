import Foundation
import Testing
@testable import AllInOneIMECore

struct SpokenRepeatTests {
    private func parse(_ text: String, month: Int = 12, day: Int = 26) throws -> String {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = try #require(TimeZone(identifier: "Asia/Tokyo"))
        let now = try #require(calendar.date(from: DateComponents(year: 2026, month: month, day: day, hour: 10)))
        let draft = ReminderParser(calendar: calendar) { _ in [] }.parse(text, now: now)
        let due = draft.due.map { "\($0.month ?? 0)/\($0.day ?? 0)" + ($0.hour.map { " \($0):\(draft.due?.minute ?? 0)" } ?? "") } ?? "-"
        return (draft.title == text ? "" : draft.title + "|") + due + (draft.writtenAsRepeating ? "" : "|once")
    }

    @Test(arguments: [
        "매주 월, 수 10시 회의": "12/28 10:0", "매주 월수금 오전 7시 운동": "12/28 7:0", "매주 토일 오전 9시 청소": "12/27 9:0", "매주 토 오전 9시 청소": "1/2 9:0",
        "매주 토요일, 화요일 오전 9시 청소": "12/29 9:0", "매주 화·목요일 수업": "12/29", "毎週月・水の10時に会議": "12/28 10:0", "毎週月水金の午前7時に運動": "12/28 7:0",
        "毎週土日の午前9時に掃除": "12/27 9:0", "毎週土の午前9時に掃除": "1/2 9:0", "毎週土曜と火曜の午前9時に掃除": "12/29 9:0", "毎週火・木曜にレッスン": "12/29",
        "평일 매일 9시 회의": "12/28 9:0", "평일마다 오전 9시 회의": "12/28 9:0", "平日毎朝9時に朝会": "12/28 9:0", "平日は毎日午前9時に朝会": "12/28 9:0",
        "週末ごとに登山": "12/26", "주말마다 등산": "12/26",
    ])
    func theNextOfTheNamedDays(text: String, due: String) throws { #expect(try parse(text) == due) }

    @Test(arguments: [
        "매월 말일 정산": "12/31", "매달 말 정산": "12/31", "毎月末に精算": "12/31", "毎月末日の午前9時に精算": "12/31 9:0", "매달 첫째 월요일 회의": "1/4",
        "매월 넷째 토요일 오전 9시 청소": "1/23 9:0", "매월 넷째 토요일 오후 9시 청소": "12/26 21:0", "매달 둘째 주 화요일 오전 10시 회의": "1/12 10:0", "매달 마지막 월요일 회의": "12/28",
        "毎月第1月曜に会議": "1/4", "毎月第4土曜日の午前9時に掃除": "1/23 9:0", "毎月第一・第三水曜に資源ごみ": "1/6", "毎月第4・5火曜にごみ": "12/29",
        "毎月最終金曜の午後3時に会議": "1/29 15:0", "매월 10일과 20일 지급": "1/10", "毎月10日と20日に支払い": "1/10",
    ])
    func theNextDayOfTheMonth(text: String, due: String) throws { #expect(try parse(text) == due) }

    @Test func theLastDayOfTheMonthStaysTheLast() throws {
        #expect(try parse("毎月末の午前9時に精算", day: 31) == "1/31 9:0")
        #expect(try parse("매월 말일 오전 9시 정산", day: 31) == "1/31 9:0")
    }

    @Test(arguments: [
        "격주 토요일 청소": "1/9", "隔週土曜に掃除": "1/9", "매주 토요일 청소": "1/2", "毎週土曜に掃除": "1/2", "격주 토요일 오후 9시 청소": "12/26 21:0",
    ])
    func aWeekdayWithoutAClockMovesByItsInterval(text: String, due: String) throws { #expect(try parse(text) == due) }

    @Test(arguments: [
        "아침 7시마다 운동": "12/27 7:0", "저녁 9시마다 약": "12/26 21:0", "오전 9시마다 약": "12/27 9:0", "9시마다 약": "12/26 21:0", "아침이면 7시에 운동": "운동|12/27 7:0|once",
        "朝7時ごとに運動": "12/27 7:0", "토요일 오전 9시 반마다 청소": "1/2 9:30",
    ])
    func everyClockIsAClock(text: String, due: String) throws { #expect(try parse(text) == due) }

    @Test(arguments: [
        "내일 오전 9시에 팀마다 공지": "팀마다 공지|12/27 9:0|once", "내일 오전 9시 파일마다 확인": "파일마다 확인|12/27 9:0|once", "내일 3시 도시마다 연락": "도시마다 연락|12/27 15:0|once",
        "내일 3시 손님 한 분마다 인사": "손님 한 분마다 인사|12/27 15:0|once", "내일 3시 반마다 점검": "내일 3시 반마다 점검|12/27 15:30",
        "날마다 오전 9시 약": "12/27 9:0", "해마다 1월 1일 인사": "1/1", "달마다 5일 월세": "1/5", "휴일마다 오전 9시 산책": "12/27 9:0", "내일 9시 部署ごとに連絡": "部署ごとに連絡|12/27 9:0|once",
    ])
    func onlyATimeRepeats(text: String, expected: String) throws {
        let expected = expected.hasPrefix(text + "|") ? String(expected.dropFirst(text.count + 1)) : expected
        #expect(try parse(text) == expected)
    }

    @Test(arguments: [
        "매주 일 보고": "매주 일 보고", "매주 금 시세 확인": "매주 금 시세 확인", "毎週水やりをする": "毎週水やりをする", "毎週木工教室に行く": "毎週木工教室に行く", "매주 월 일정 확인": "매주 월 일정 확인",
    ])
    func aWordThatBeginsLikeAWeekdayIsNone(text: String, title: String) throws { #expect(try parse(text).hasPrefix("-")) }

    @Test(arguments: [
        "隔月第4土曜日の午前9時に掃除": "2/27 9:0", "격월 넷째 토요일 오전 9시 청소": "2/27 9:0", "隔月第4土曜日の午後9時に掃除": "12/26 21:0", "격월 첫째 월요일 회의": "1/4",
        "隔月末に精算": "12/31", "매주월수금 오전 7시 운동": "12/28 7:0", "매주월·수 10시 회의": "12/28 10:0", "매주토 오전 9시 청소": "1/2 9:0", "격주월수금 오전 7시 운동": "12/28 7:0",
        "매달26일, 말일 오전 9시 정산": "12/31 9:0", "毎月26日と末日の午前9時に精算": "12/31 9:0", "격월 26일과 28일 오전 9시 점검": "12/28 9:0", "격월 10일과 26일 오전 9시 점검": "2/10 9:0",
    ])
    func theIntervalCountsFromTheNextOne(text: String, due: String) throws { #expect(try parse(text) == due) }

    @Test(arguments: [
        "매월 10일과 20일 지급": "12/20", "매월 10일, 20일 오전 9시 지급": "12/20 9:0", "매달 5·15·25일 지급": "12/15", "매월 15일과 말일 정산": "12/15", "毎月10日と20日に支払い": "12/20",
        "毎月5、15、25日の午前9時に支払い": "12/25 9:0", "毎月十日と二十日に支払い": "12/20", "毎月10日・末日に支払い": "12/31", "毎月第1・第3水曜に資源ごみ": "12/16",
    ])
    func theNextOfSeveralDaysOfTheMonth(text: String, due: String) throws { #expect(try parse(text, day: 15) == due) }

    @Test func aDayThatAMonthLacksIsSkipped() throws {
        #expect(try parse("毎月31日の午前9時に精算", day: 31) == "1/31 9:0")
        #expect(try parse("격월 31일 오전 9시 정산", day: 31) == "8/31 9:0")
    }

    @Test func aSkippedWeekIsAWholeOne() throws {
        for text in ["격주 월토 오전 9시 운동", "隔週月・土の午前9時に運動"] {
            #expect(try parse(text) == "1/4 9:0")
            #expect(try parse(text, day: 23) == "12/26 9:0")
            #expect(try parse(text, day: 27) == "12/28 9:0")
        }
        #expect(try parse("격주 토일 오전 9시 청소") == "12/27 9:0")
        #expect(try parse("매주 월토 오전 9시 운동") == "12/28 9:0")
        #expect(try parse("평일마다 오전 9시 회의", day: 25) == "12/28 9:0")
    }

    @Test func theSameDayNamedTwiceIsOne() throws {
        #expect(try parse("毎月31日と末日の午前9時に精算", month: 5, day: 31) == "6/30 9:0")
        #expect(try parse("매월 31일과 말일 오전 9시 정산", month: 5, day: 31) == "6/30 9:0")
        #expect(try parse("毎月第4・最終金曜の午前9時に会議", month: 12, day: 25) == "1/22 9:0")
    }

    @Test(arguments: [
        "내년 10월 20일 이사": "이사|2027/10/20", "来年10月20日に引っ越し": "引っ越し|2027/10/20", "来年の10月20日に引っ越し": "引っ越し|2027/10/20", "올해 10월 20일 이사": "이사|2026/10/20",
        "今年の10月20日に引っ越し": "引っ越し|2026/10/20", "내후년 3월 2일 이사": "이사|2028/3/2", "再来年3月2日に引っ越し": "引っ越し|2028/3/2", "내년 10월 20일 오후 3시 이사": "이사|2027/10/20",
        "来年1月5日に旅行": "旅行|2027/1/5", "내년 1/5 오후 3시 여행": "여행|2027/1/5", "来年1/5の15時に旅行": "旅行|2027/1/5", "내달 5일 월세": "월세|2026/2/5",
    ])
    func aNamedYearIsTheYear(text: String, expected: String) throws {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = try #require(TimeZone(identifier: "Asia/Tokyo"))
        let now = try #require(calendar.date(from: DateComponents(year: 2026, month: 1, day: 3, hour: 10)))
        let draft = ReminderParser(calendar: calendar) { _ in [] }.parse(text, now: now), due = try #require(draft.due)
        #expect("\(draft.title)|\(due.year ?? 0)/\(due.month ?? 0)/\(due.day ?? 0)" == expected)
    }

    @Test(arguments: [
        "올해 3/4 분기 보고서 작성", "내년 1/4 분기 계획 세우기", "올해 1/3 정도 남은 예산 확인", "今年1/3の予算を見直す", "来年1/4半期の計画を作る", "今年1/3的預算要重做", "今年1/2的目標", "今年2/3的時間過去了",
    ])
    func aFractionIsNoDate(text: String) throws { #expect(try parse(text) == "-|once") }

    @Test(arguments: [
        "今年4月1日から毎月1日の午前9時に家賃": "1/1 9:0", "올해 9월 25일부터 매월 25일 오전 9시 월급": "1/25 9:0", "올해 10월 20일부터 매일 아침 7시 약": "12/27 7:0",
        "올해 3월 2일부터 매주 월요일 오전 9시 회의": "12/28 9:0", "今年3月2日から毎週月曜の午前9時に会議": "12/28 9:0", "올해 12월 30일부터 매일 아침 7시 약": "12/30 7:0",
        "올해 12월 25일부터 이틀마다 오전 9시 약": "12/27 9:0", "올해 12월 1일부터 매주 오전 9시 보고": "12/29 9:0", "올해 5월 1일부터 매년 오전 9시 점검": "5/1 9:0",
        "今年12月24日から3日ごとに午前9時に薬": "12/27 9:0", "올해 12월 7일부터 격주 월요일 오전 9시 회의": "1/4 9:0", "今年12月21日から隔週月曜の午前9時に会議": "1/4 9:0",
        "今年11月10日から毎月午前9時に点検": "1/10 9:0", "2026年4月1日から毎月1日の午前9時に家賃": "1/1 9:0", "올해 3월 3일부터 매주 월요일 오전 9시 회의": "12/28 9:0",
        "今年3月5日の領収書を明日の午後3時に出す": "今年3月5日の領収書を出す|12/27 15:0|once", "今年12月25日の午後3時の会議の議事録": "会議の議事録|12/25 15:0|once",
        "12/30 정도 오후 3시 방문": "정도 방문|12/30 15:0|once", "내년 10/20 갱신": "갱신|10/20|once",
        "올해 3/4 분기 보고서 내일 오후 3시": "올해 3/4 분기 보고서|12/27 15:0|once", "今年の1/2の目標を明日9時に確認する": "今年の1/2の目標を確認する|12/27 9:0|once",
    ])
    func aDayOfThisYearThatIsPastIsNotTheNextOne(text: String, due: String) throws { #expect(try parse(text) == due) }

    @Test func everyOtherSundayAndWednesday() throws {
        #expect(try parse("隔週日・水の午前9時に掃除", day: 27) == "1/6 9:0")
    }

    @Test func aPastStartKeepsItsRepeatBesideTheDetector() throws {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = try #require(TimeZone(identifier: "Asia/Tokyo"))
        let now = try #require(calendar.date(from: DateComponents(year: 2026, month: 12, day: 26, hour: 10)))
        let start = try #require(calendar.date(from: DateComponents(year: 2026, month: 10, day: 20, hour: 12)))
        let parser = ReminderParser(calendar: calendar) { text in
            text.range(of: "10월 20일").map { [ReminderParser.Match(range: $0, date: start)] } ?? []
        }
        let draft = parser.parse("올해 10월 20일부터 매일 아침 7시 약", now: now)
        #expect(draft.writtenAsRepeating && draft.due?.month == 12 && draft.due?.day == 27 && draft.due?.hour == 7)
    }
}

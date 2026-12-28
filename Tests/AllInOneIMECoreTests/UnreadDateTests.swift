import Foundation
import Testing
@testable import AllInOneIMECore

struct UnreadDateTests {
    private func parse(_ text: String) throws -> String {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = try #require(TimeZone(identifier: "Asia/Tokyo"))
        let now = try #require(calendar.date(from: DateComponents(year: 2026, month: 12, day: 26, hour: 10)))
        let draft = ReminderParser(calendar: calendar) { _ in [] }.parse(text, now: now)
        let due = draft.due.map {
            "\($0.year ?? 0)/\($0.month ?? 0)/\($0.day ?? 0)" + ($0.hour.map { " \($0):\(draft.due?.minute ?? 0)" } ?? "")
        }
        return (draft.title == text ? "" : draft.title + "|") + (due ?? "-") + (draft.writtenAsRepeating ? "|repeats" : "")
    }

    @Test(arguments: [
        "다음 주부터 매일 오전 9시 약": "2026/12/28 9:0", "다음 달부터 이틀마다 오전 9시 약": "2027/1/1 9:0", "다음 주부터 매주 오전 9시 보고": "2026/12/28 9:0",
        "내년부터 매일 아침 7시 운동": "2027/1/1 7:0", "1월부터 매일 오전 9시 약": "2027/1/1 9:0", "다음 달부터 평일 매일 오전 9시 회의": "2027/1/1 9:0", "다음 주부터 매일 약 먹기": "2026/12/28",
        "다다음 주부터 매일 오전 9시 약": "2027/1/4 9:0", "다음다음 주부터 매일 오전 9시 약": "2027/1/4 9:0", "다음 달부터 매월 오전 9시 점검": "2027/1/1 9:0", "내달부터 매일 오전 9시 약": "2027/1/1 9:0",
        "来月から毎日午前9時に薬": "2027/1/1 9:0", "来週から3日ごとに午前9時に薬": "2026/12/28 9:0", "来月から毎週午前9時に報告": "2027/1/1 9:0", "来週から毎朝7時に運動": "2026/12/28 7:0",
        "再来週から毎日午前9時に薬": "2027/1/4 9:0", "翌月から毎日午前9時に薬": "2027/1/1 9:0", "来年1月から毎日午前9時に薬": "2027/1/1 9:0",
        "3일 후부터 매주 월요일 오전 9시 회의": "2027/1/4 9:0", "3일 후부터 매일 오전 9시 약": "2026/12/29 9:0", "1週間後から毎週月曜の午前9時に会議": "2027/1/4 9:0",
    ])
    func everyRepeatBeginsAtTheWrittenStart(text: String, due: String) throws { #expect(try parse(text) == due + "|repeats") }

    @Test(arguments: [
        "이번 주부터 매일 오전 9시 약": "2026/12/27 9:0", "이달부터 매일 오전 9시 약": "2026/12/27 9:0", "올해부터 매일 오전 9시 약": "2026/12/27 9:0", "12월부터 매일 오전 9시 약": "2026/12/27 9:0",
        "今月から毎日午前9時に薬": "2026/12/27 9:0", "今週から毎日午後9時に薬": "2026/12/26 21:0", "오늘부터 매일 오전 9시 약": "2026/12/27 9:0",
    ])
    func aStartAlreadyPastBeginsNow(text: String, due: String) throws { #expect(try parse(text) == due + "|repeats") }

    @Test(arguments: [
        "2월 29일 오후 3시 회의": "회의|2028/2/29 15:0", "2월 29일 회의": "회의|2028/2/29", "2/29 오후 3시 회의": "회의|2028/2/29 15:0", "2028년 2월 29일 오후 3시 회의": "회의|2028/2/29 15:0",
        "2月29日15時に会議": "会議|2028/2/29 15:0", "2月29日に会議": "会議|2028/2/29", "二月二十九日の15時に会議": "会議|2028/2/29 15:0", "매년 2월 29일 오전 9시 전화": "2028/2/29 9:0|repeats",
        "1월 5일회의 오후 3시": "회의|2027/1/5 15:0", "12월 25일 오후 3시 회의": "회의|2027/12/25 15:0",
    ])
    func aDayWithoutAYearIsTheNextThatExists(text: String, expected: String) throws { #expect(try parse(text) == expected) }

    @Test(arguments: [
        "2027년 2월 29일 오후 3시 회의", "올해 2월 29일 오후 3시 회의", "4월 31일 오후 3시 회의", "2월 30일 3시 회의", "13월 5일 오후 3시 회의", "2027年2月29日15時に会議", "来年2月29日15時に会議",
        "4月31日15時に会議", "4月31日の午前9時に会議", "다음 주부터 오전 9시 출근", "1월부터 오전 9시 출근", "연말부터 오전 9시 출근", "다음 달 말부터 오전 9시 출근", "내년 초부터 오전 9시 출근", "来週から午前9時に出勤",
        "来月から9時に出社", "1月から午前9時に出勤", "年末から午前9時に出勤", "来月半ばから午前9時に出勤",
    ])
    func aDateNotUnderstoodLeavesTheTimeOpen(text: String) throws { #expect(try parse(text) == "-") }

    @Test(arguments: ["다음 달 말부터 매일 오전 9시 약", "연말부터 매일 오전 9시 약", "来月半ばから毎日午前9時に薬", "4월 31일부터 매일 오전 9시 약"])
    func aRepeatWhoseStartIsNotUnderstoodHasNoTime(text: String) throws { #expect(try parse(text) == "-|repeats") }

    @Test(arguments: [
        "오전 9시부터 회의": "회의|2026/12/27 9:0", "오후 3시부터 4시까지 회의": "회의|2026/12/26 15:0", "3월 신제품 회의 오후 3시": "3월 신제품 회의|2026/12/26 15:0", "오후 3시 제주부터 연락": "제주부터 연락|2026/12/26 15:0",
        "오후 3시 배달부터 확인": "배달부터 확인|2026/12/26 15:0", "1월부터 3월까지 매출 자료 오후 3시 제출": "1월부터 3월까지 매출 자료 제출|2026/12/26 15:0", "3월 5일생 친구 오후 3시 전화": "3월 5일생 친구 전화|2026/12/26 15:0",
        "午前9時から会議": "会議|2026/12/27 9:0", "15時に田中さんから電話": "田中さんから電話|2026/12/26 15:0", "1月から3月の資料を15時に送る": "1月から3月の資料を送る|2026/12/26 15:0",
        "来週からの予定を15時に確認する": "来週からの予定を確認する|2026/12/26 15:0", "3月5日間の記録を15時に送る": "3月5日間の記録を送る|2026/12/26 15:0",
    ])
    func whatIsNoStartKeepsItsClock(text: String, expected: String) throws { #expect(try parse(text) == expected) }

    @Test(arguments: ["来年1月5日 10時 会議": "2027/1/5 10:0", "1月5日 10時 会議": "2027/1/5 10:0", "来年3月2日 15時 面談": "2027/3/2 15:0"])
    func aKanjiSentenceKeepsItsDay(text: String, due: String) throws { #expect(try parse(text).hasSuffix("|" + due)) }

    @Test(arguments: [
        "다음 주부터 휴가라 오후 5시에 인수인계": "2026/12/26 17:0", "3월부터 시작하는 프로젝트 회의 오후 2시": "2026/12/26 14:0", "내년부터 적용되는 규정 오후 3시에 검토": "2026/12/26 15:0",
        "다음 달부터 오르는 월세 오후 5시에 문의": "2026/12/26 17:0", "2020년부터 쓴 노트북 오후 3시 수리": "2026/12/26 15:0", "다음 주 회의 자료 오후 3시에 전달": "2026/12/26 15:0",
        "来週から休みなので18時に引き継ぎ": "2026/12/26 18:0", "来月から始まる研修の資料を15時に送る": "2026/12/26 15:0", "4月から値上げの件で15時に電話": "2026/12/26 15:0", "来週の会議の資料を15時に送る": "2026/12/26 15:0",
        "내년부터 적용되는 규정 12/30 오후 3시까지 검토": "2026/12/30 15:0", "来年から使う手帳を12/30の15時に買う": "2026/12/30 15:0", "이번 주 매일 오전 9시 약": "2026/12/27 9:0|repeats",
    ])
    func wordsAboutAnotherTimeLeaveTheClockAlone(text: String, due: String) throws {
        let read = try parse(text)
        #expect(read == due || read.hasSuffix("|" + due))
    }

    @Test(arguments: [
        "다음 주 오후 3시 회의", "다음 달 오전 9시 건강검진", "다음 달 초 오전 9시 회의", "3월 오후 3시 회의", "来週の15時に会議", "来月の午前9時に健康診断", "週明け9時に会議", "2/30 오후 3시 회의",
        "4/31の15時に会議", "오전 9시 출근 다음 주부터",
    ])
    func aWeekOrAMonthBesideTheClockIsNotToday(text: String) throws { #expect(try parse(text) == "-") }

    @Test(arguments: [
        "週明けから毎朝8時に出勤", "来年度から毎朝8時に出勤", "新年度から毎朝8時に出勤", "来月初旬から毎日午前9時に薬", "月初めから毎日午前9時に薬", "年初から毎日午前9時に薬", "来年の春から毎日午前9時に薬", "来月第2週から毎日午前9時に薬",
        "1월 초순부터 매일 오전 9시 약", "다음 주 중반부터 매일 오전 9시 약", "내년 봄부터 매일 오전 9시 운동", "상반기부터 매일 오전 9시 보고", "다음 주 매일 오전 9시 회의", "来週毎日午前9時に会議",
    ])
    func aVagueStartLeavesTheRepeatOpen(text: String) throws { #expect(try parse(text) == "-|repeats") }
}

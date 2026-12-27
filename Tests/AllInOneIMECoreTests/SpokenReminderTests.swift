import Foundation
import Testing
@testable import AllInOneIMECore

struct SpokenReminderTests {
    private static let calendar: Calendar = {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "Asia/Tokyo") ?? .current
        return calendar
    }()

    private func parse(_ text: String, detector: [String: DateComponents] = [:]) throws -> String {
        let now = try #require(Self.calendar.date(from: DateComponents(year: 2026, month: 12, day: 26, hour: 20, minute: 30)))
        let found = try detector.map { word, day in (word, try #require(Self.calendar.date(from: day))) }
        let parser = ReminderParser(calendar: Self.calendar) { text in
            found.compactMap { word, date in text.range(of: word).map { ReminderParser.Match(range: $0, date: date) } }
        }
        let draft = parser.parse(text, now: now)
        let due = draft.due.map { "\($0.month ?? 0)/\($0.day ?? 0)" + ($0.hour.map { " \($0):\(draft.due?.minute ?? 0)" } ?? "") } ?? "-"
        return "\(draft.title)|\(due)" + (draft.writtenAsRepeating ? "|repeats" : "")
    }

    @Test(arguments: [
        "明日の3:30に会議": "会議|12/27 15:30", "내일 3:30 PM 회의": "회의|12/27 15:30", "12/30 오후 3시 회의": "회의|12/30 15:0",
        "1時間30分後に電話": "電話|12/26 22:0", "1시간 30분 뒤 회의": "회의|12/26 22:0", "午後0時に昼食": "昼食|12/27 12:0",
        "夜1時に就寝": "就寝|12/27 1:0", "내일저녁8시 약속": "약속|12/27 20:0", "3時10分前に集合": "集合|12/27 14:50",
        "지난주 금요일 회의록": "회의록|12/18", "先月5日の請求書": "請求書|11/5", "土曜 10時 ジム": "ジム|1/2 10:0",
        "明日の夜 飲み会": "飲み会|12/27 18:0", "3日後に会議 10時": "会議|12/29 10:0", "明晩8時に食事": "食事|12/27 20:0",
        "월요일마다 9시 회의": "월요일마다 9시 회의|12/28 9:0|repeats", "매일유업 내일 3시 미팅": "매일유업 미팅|12/27 15:0", "내일 3-4시 강남": "강남|12/27 15:0", "来週日曜日15時 ゴルフ": "ゴルフ|1/3 15:0",
        "今週日曜の10時に会議": "会議|12/27 10:0", "毎週日曜10時 教会": "毎週日曜10時 教会|12/27 10:0|repeats",
        "来週天ぷら 金曜19時": "来週天ぷら|1/1 19:0", "내일 두 시나리오 발표": "두 시나리오 발표|12/27",
    ])
    func timesAreReadWhole(text: String, expected: String) throws {
        #expect(try parse(text) == expected)
    }

    @Test(arguments: [
        "一時停止の件", "二日酔いの薬を買う", "四日市のホテル", "5일 출장", "とうきょうに行く", "べんきょうする",
        "京都五日游攻略", "一日三餐", "2月30日の会議", "두 시나리오 비교", "13월 5일 회의",
    ])
    func whatIsNoTimeStays(text: String) throws {
        #expect(try parse(text) == "\(text)|-")
    }

    @Test func anotherLanguagesDayIsItsOwnReadersToRead() throws {
        let tomorrow = DateComponents(year: 2026, month: 12, day: 27, hour: 15, minute: 30)
        #expect(try parse("call 김대리 tomorrow at 3:30pm", detector: ["tomorrow at 3:30pm": tomorrow]) == "call 김대리|12/27 15:30")
        #expect(try parse("明天下午3:30和さくら吃饭", detector: ["明天下午3:30": tomorrow]) == "和さくら吃饭|12/27 15:30")
        let morning = DateComponents(year: 2026, month: 12, day: 27, hour: 9, minute: 30)
        #expect(try parse("明天上午9時半打電話俾媽媽", detector: ["明天上午9时半": morning]) == "打電話俾媽媽|12/27 9:30")
        let nextMonth = DateComponents(year: 2027, month: 1, day: 28, hour: 10)
        #expect(try parse("下個月28日10時跟さくら見面", detector: ["下个月28日10时": nextMonth]) == "跟さくら見面|1/28 10:0")
        let nextYear = DateComponents(year: 2027, month: 12, day: 30)
        #expect(try parse("明年12月30日跟さくら見面", detector: ["明年12月30日": nextYear]) == "跟さくら見面|12/30")
        let sunday = DateComponents(year: 2026, month: 12, day: 27, hour: 21)
        #expect(try parse("週日21時跟さくら吃飯", detector: ["周日21时": sunday]) == "跟さくら吃飯|12/27 21:0")
    }

    @Test func aJapaneseTimeAfterChineseWordsIsReadWhole() throws {
        let threeTomorrow = DateComponents(year: 2026, month: 12, day: 27, hour: 15)
        let text = "真的还不错明日の午後3時に会議"
        #expect(try parse(text) == "真的还不错会議|12/27 15:0")
        #expect(try parse(text, detector: ["明日": threeTomorrow, "3時": threeTomorrow]) == "真的还不错会議|12/27 15:0")
    }
}

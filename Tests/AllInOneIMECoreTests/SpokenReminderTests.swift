import Foundation
import Testing
@testable import AllInOneIMECore

struct SpokenReminderTests {
    private static let calendar: Calendar = {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "Asia/Tokyo") ?? .current
        return calendar
    }()

    private func parse(_ text: String, at clock: (hour: Int, minute: Int) = (20, 30), detector: [String: DateComponents] = [:]) throws -> String {
        let start = DateComponents(year: 2026, month: 12, day: 26, hour: clock.hour, minute: clock.minute)
        let now = try #require(Self.calendar.date(from: start))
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
        "월요일마다 9시 회의": "월요일마다 9시 회의|12/28 9:0|repeats", "매주월요일 오전 9시 회의": "매주월요일 오전 9시 회의|12/28 9:0|repeats",
        "매일아침 7시 운동": "매일아침 7시 운동|12/27 7:0|repeats", "매일오후3시 회의": "매일오후3시 회의|12/27 15:0|repeats",
        "매달5일까지 월세": "매달5일까지 월세|1/5|repeats",
        "격주월요일 오전 9시 회의": "격주월요일 오전 9시 회의|12/28 9:0|repeats", "격주 월요일 오전 9시 회의": "격주 월요일 오전 9시 회의|12/28 9:0|repeats",
        "격일로 9시 운동": "격일로 9시 운동|12/26 21:0|repeats", "아침마다 7시 운동": "아침마다 7시 운동|12/27 7:0|repeats",
        "隔週月曜9時に定例": "隔週月曜9時に定例|12/28 9:0|repeats", "2週間ごとに月曜9時に掃除": "2週間ごとに月曜9時に掃除|12/28 9:0|repeats",
        "마다가스카르 여행 내일 3시": "마다가스카르 여행|12/27 15:0", "毎週月曜9時に会議": "毎週月曜9時に会議|12/28 9:0|repeats", "매일유업 내일 3시 미팅": "매일유업 미팅|12/27 15:0", "내일 3-4시 강남": "강남|12/27 15:0", "来週日曜日15時 ゴルフ": "ゴルフ|1/3 15:0",
        "今週日曜の10時に会議": "会議|12/27 10:0", "毎週日曜10時 教会": "毎週日曜10時 教会|12/27 10:0|repeats",
        "来週天ぷら 金曜19時": "来週天ぷら|1/1 19:0", "내일 두 시나리오 발표": "두 시나리오 발표|12/27",
    ])
    func timesAreReadWhole(text: String, expected: String) throws {
        #expect(try parse(text) == expected)
    }

    @Test(arguments: [
        "一時停止の件", "二日酔いの薬を買う", "四日市のホテル", "5일 출장", "とうきょうに行く", "べんきょうする",
        "京都五日游攻略", "一日三餐", "2月30日の会議", "두 시나리오 비교", "미세먼지 3 PM2.5 확인", "3PM들 확인", "3PMさんと会議", "13월 5일 회의",
    ])
    func whatIsNoTimeStays(text: String) throws {
        #expect(try parse(text) == "\(text)|-")
    }

    @Test func anotherLanguagesDayIsItsOwnReadersToRead() throws {
        let tomorrow = DateComponents(year: 2026, month: 12, day: 27, hour: 15, minute: 30)
        #expect(try parse("call 김대리 tomorrow at 3:30pm", detector: ["tomorrow at 3:30pm": tomorrow]) == "call 김대리|12/27 15:30")
        #expect(try parse("明天下午3:30和さくら吃饭", detector: ["明天下午3:30": tomorrow]) == "和さくら吃饭|12/27 15:30")
        #expect(try parse("今晚12点半开会", at: (0, 5)) == "开会|12/27 0:30")
        #expect(try parse("24:30 call Bob", at: (0, 5)) == "call Bob|12/27 0:30")
        #expect(try parse("밤 12시 반 회의", at: (0, 5)) == "회의|12/26 0:30")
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

    @Test(arguments: [
        "내일 05:30 운동": "운동|12/27 5:30", "明日の05:30に起床": "起床|12/27 5:30", "明日の05時30分に起床": "起床|12/27 5:30",
        "내일 05시 30분 운동": "운동|12/27 5:30", "明日の０５：３０に起床": "起床|12/27 5:30", "05:30に起床": "起床|12/27 5:30",
        "明日の5:30に帰る": "帰る|12/27 17:30", "내일 5시 30분 퇴근": "퇴근|12/27 17:30", "明日の午後05:30に帰る": "帰る|12/27 17:30",
        "내일 05:30 PM 퇴근": "퇴근|12/27 17:30", "明日の00:30に寝る": "寝る|12/27 0:30", "明日の12:30に昼食": "昼食|12/27 12:30",
        "明日の05:30PMに集合": "集合|12/27 17:30", "내일 05:30PM에 집합": "집합|12/27 17:30", "明日の05:30amに集合": "集合|12/27 5:30",
        "05:30 집합": "집합|12/27 5:30", "０５：３０ 집합": "집합|12/27 5:30", "05:30-09:45 집합": "집합|12/27 5:30", "내일 05:30PM운동": "운동|12/27 17:30", "내일 05:30PM으로 변경": "으로 변경|12/27 17:30",
        "내일 05:30 p.m. 회의": "회의|12/27 17:30", "明日の05:30 p.m.に集合": "集合|12/27 17:30", "내일 05:30 a.m. 운동": "운동|12/27 5:30",
        "내일 05:30~06:30 PM 회의": "회의|12/27 17:30", "내일 05:30~06:30AM 회의": "회의|12/27 5:30", "내일 05:30 p.m운동": "운동|12/27 17:30",
        "내일 05:30ＰＭ 확인": "확인|12/27 17:30", "明日の05:30ＰＭに会議": "会議|12/27 17:30", "05:30 p.m. 회의": "회의|12/27 17:30", "every day 15:00 회의": "every day 15:00 회의|12/27 15:0|repeats", "5:30 집합": "집합|12/27 17:30",
        "明日の〇五時三十分に集合": "集合|12/27 5:30", "明日の五時三十分に集合": "集合|12/27 17:30", "明日の十時に集合": "集合|12/27 10:0",
    ])
    func aLeadingZeroIsTheTwentyFourHourClock(text: String, expected: String) throws {
        #expect(try parse(text) == expected)
    }

    @Test(arguments: [
        "明日の1時10分前に集合": "集合|12/27 12:50", "내일 1시 10분 전 집합": "집합|12/27 12:50", "明日の6時10分前に集合": "集合|12/27 5:50",
        "내일 6시 10분 전 집합": "집합|12/27 5:50", "明日の12時10分前に集合": "集合|12/27 11:50", "내일 12시 10분 전 집합": "집합|12/27 11:50",
        "明日の午後1時10分前に集合": "集合|12/27 12:50", "내일 오후 1시 10분 전 집합": "집합|12/27 12:50", "明日の午前1時10分前に集合": "集合|12/27 0:50",
        "明日の24時10分前に集合": "集合|12/27 23:50", "내일 24시 10분 전 집합": "집합|12/27 23:50", "明日の05時10分前に起床": "起床|12/27 4:50",
        "明日の夜1時10分前に就寝": "就寝|12/28 0:50", "3日後の1時10分前に集合": "集合|12/29 12:50", "明日の昼3時に集合": "集合|12/27 15:0", "明日の昼3時10分前に集合": "集合|12/27 14:50",
        "내일 3시 10분 전까지 집합": "집합|12/27 14:50", "내일 두 시 삼십 분에 회의": "회의|12/27 14:30", "내일 밤열두시에 배포": "배포|12/28 0:0",
        "明日の深夜1時にリリース": "リリース|12/28 1:0", "明日の未明1時にリリース": "リリース|12/27 1:0",
        "3日後の夜1時10分前に集合": "集合|12/30 0:50", "3日後の夜1時に集合": "集合|12/30 1:0", "3일 뒤 밤 1시 집합": "집합|12/30 1:0",
        "明日の9時10分前後に集合": "集合|12/27 9:10",
    ])
    func minutesBeforeAnHourAreTakenOffTheHourMeant(text: String, expected: String) throws {
        #expect(try parse(text) == expected)
    }

    @Test func minutesBeforeAnHourArePastOnceTheyAre() throws {
        #expect(try parse("1時10分前に集合", at: (12, 45)) == "集合|12/26 12:50")
        #expect(try parse("1時10分前に集合", at: (12, 55)) == "集合|12/27 12:50")
        #expect(try parse("1시 10분 전 집합", at: (12, 45)) == "집합|12/26 12:50")
        #expect(try parse("1시 10분 전 집합", at: (12, 55)) == "집합|12/27 12:50")
        #expect(try parse("今日の6時10分前に集合", at: (9, 0)) == "集合|12/26 17:50")
        #expect(try parse("0時10分前に就寝", at: (23, 40)) == "就寝|12/26 23:50")
        #expect(try parse("0時10分前に就寝", at: (23, 55)) == "就寝|12/27 23:50")
    }

    @Test func minutesBeforeAnHourOnTodaysWeekday() throws {
        #expect(try parse("土曜の1時10分前に集合", at: (12, 45)) == "集合|12/26 12:50")
        #expect(try parse("土曜の1時10分前に集合", at: (12, 55)) == "集合|1/2 12:50")
        #expect(try parse("토요일 1시 10분 전 집합", at: (12, 45)) == "집합|12/26 12:50")
        #expect(try parse("토요일 1시 10분 전 집합", at: (12, 55)) == "집합|1/2 12:50")
        #expect(try parse("土曜の05:30に起床", at: (4, 0)) == "起床|12/26 5:30")
        #expect(try parse("토요일 05:30 운동", at: (6, 0)) == "운동|1/2 5:30")
        #expect(try parse("土曜の24時10分前に集合", at: (23, 30)) == "集合|12/26 23:50")
    }

    @Test(arguments: [
        "내일 09:30~10:30 PM 회의": "회의|12/27 21:30", "내일 9:30~10:30 PM 회의": "회의|12/27 21:30", "내일 11:30~1:30 PM 회의": "회의|12/27 11:30",
        "내일 9~10 PM 회의": "회의|12/27 21:0", "내일 11~1 PM 회의": "회의|12/27 11:0", "내일 9시부터 오후 6시까지 근무": "근무|12/27 9:0",
        "내일 7시부터 밤 9시까지 공부": "공부|12/27 19:0", "내일 10시부터 새벽 2시까지 작업": "작업|12/27 22:0", "내일 3~4시 회의": "회의|12/27 15:0",
        "내일 9시~18시 근무": "근무|12/27 9:0", "내일 9:30~10:30 AM 회의": "회의|12/27 9:30", "내일 세 시 PM 회의": "회의|12/27 15:0",
        "明日の09:30〜10:30 PM 会議": "会議|12/27 21:30", "明日の11:30〜1:30 PM 会議": "会議|12/27 11:30", "明日の9時から午後6時まで勤務": "勤務|12/27 9:0",
        "明日の7時から夜9時まで勉強": "勉強|12/27 19:0", "明日の10時から午前2時まで作業": "作業|12/27 22:0", "明日の3〜4時に会議": "会議|12/27 15:0",
        "明日の9時から18時まで勤務": "勤務|12/27 9:0", "明日の9〜10 PMに会議": "会議|12/27 21:0", "明日の9時から11時まで会議": "会議|12/27 9:0",
        "明日の12時から午前2時まで作業": "作業|12/27 0:0", "내일 05:30~18:00 근무": "근무|12/27 5:30", "내일 오후 3시 PM팀 회의": "PM팀 회의|12/27 15:0",
        "明日の15時 AMラジオ": "AMラジオ|12/27 15:0", "내일 15:00 PM 회의": "PM 회의|12/27 15:0", "내일 세 시 이분 만나기": "이분 만나기|12/27 15:0",
        "내일 세 시 이분에 회의": "회의|12/27 15:2", "내일 p.m. 05:30 회의": "회의|12/27 17:30",
        "내일 9-오후 11시 회의": "회의|12/27 21:0", "明日の三時〜四時に会議": "会議|12/27 15:0", "明日の9:30〜午後10:30には会議": "会議|12/27 21:30",
    ])
    func aRangesEndSaysWhichHalfOfTheDayItStartsIn(text: String, expected: String) throws {
        #expect(try parse(text) == expected)
    }

    @Test(arguments: [
        "한 시간 30분 뒤 회의": "회의|12/26 22:0", "한시간 30분 뒤 회의": "회의|12/26 22:0", "두 시간 반 뒤 회의": "회의|12/26 23:0",
        "열두 시간 10분 후 회의": "회의|12/27 8:40", "하루 3시간 뒤 회의": "회의|12/27 23:30", "이틀 두 시간 뒤 회의": "회의|12/28 22:30",
        "一時間30分後に会議": "会議|12/26 22:0", "1時間半後に会議": "会議|12/26 22:0", "二時間半後に会議": "会議|12/26 23:0",
        "十二時間十分後に会議": "会議|12/27 8:40", "1日と2時間後に連絡": "連絡|12/27 22:30", "1日2時間30分後に連絡": "連絡|12/27 23:0",
        "다섯 시간 사십오 분 후 약속": "약속|12/27 2:15", "반 시간 뒤 회의": "회의|12/26 21:0", "육십 분 뒤 회의": "회의|12/26 21:30", "구십오 분 뒤 회의": "회의|12/26 22:5", "십 분 뒤 회의": "회의|12/26 20:40",
        "백이십 분 뒤 회의": "백이십 분 뒤 회의|-", "약속이 이십 분 뒤": "약속이|12/26 20:50", "半日後に会議": "会議|12/27 8:30", "1日半後に会議": "会議|12/28 8:30",
        "하루 반 뒤 회의": "회의|12/28 8:30", "1週間半後に会議": "会議|1/6 8:30", "반나절 뒤 회의": "반나절 뒤 회의|-", "하루열두시간15분뒤 회의": "회의|12/28 8:45",
    ])
    func aLongWhileIsReadWhole(text: String, expected: String) throws {
        #expect(try parse(text) == expected)
    }

    @Test(arguments: [
        "明日の午前9時に김さんに電話": "김さんに電話|12/27 9:0", "明日の午前9時に3号館で集合": "3号館で集合|12/27 9:0", "15時に3号車で待ち合わせ": "3号車で待ち合わせ|12/27 15:0",
        "資料3点を明日15時に送る": "資料3点を送る|12/27 15:0", "내일 오전 9시에 さくら 만나기": "さくら 만나기|12/27 9:0", "내일 3시 5号線 타기": "5号線 타기|12/27 15:0",
        "明日の15時にnext weekの計画": "next weekの計画|12/27 15:0", "김대리와 明日の15時に会議": "김대리와会議|12/27 15:0",
    ])
    func namesAndNumbersOfAnotherLanguageLeaveTheTimeAlone(text: String, expected: String) throws {
        #expect(try parse(text) == expected)
    }

    @Test func whatIsPastTodayComesTheNextTime() throws {
        for (text, title) in [("매달 26일 오전 9시 회의", "매달 26일 오전 9시 회의"), ("毎月26日の午前9時に会議", "毎月26日の午前9時に会議")] {
            #expect(try parse(text, at: (10, 0)) == "\(title)|1/26 9:0|repeats")
            #expect(try parse(text, at: (8, 0)) == "\(title)|12/26 9:0|repeats")
        }
        #expect(try parse("26일에 오전 9시 회의", at: (10, 0)) == "회의|1/26 9:0")
        #expect(try parse("26日の午前9時に会議", at: (10, 0)) == "会議|1/26 9:0")
        #expect(try parse("26日の午後9時に会議", at: (10, 0)) == "会議|12/26 21:0")
        #expect(try parse("매일 오전 9시 운동", at: (10, 0)) == "매일 오전 9시 운동|12/27 9:0|repeats")
        #expect(try parse("매주 토요일 오전 9시 운동", at: (10, 0)) == "매주 토요일 오전 9시 운동|1/2 9:0|repeats")
        #expect(try parse("毎年12月26日の午前9時に電話", at: (10, 0)) == "毎年12月26日の午前9時に電話|12/26 9:0|repeats")
        #expect(try parse("매일 오늘 오전 9시 약", at: (10, 0)) == "매일 오늘 오전 9시 약|12/27 9:0|repeats")
    }

    @Test(arguments: [
        "1.5時間後に会議": "会議|12/26 22:0", "1.5시간 뒤 회의": "회의|12/26 22:0", "2.5日後に会議": "会議|12/29 8:30", "0.5시간 뒤 회의": "회의|12/26 21:0",
    ])
    func decimalsAreReadWhole(text: String, expected: String) throws {
        #expect(try parse(text) == expected)
    }
}

import Foundation
import Testing
@testable import AllInOneIMECore

struct JapaneseReminderTimesAcceptanceTests {
    typealias Case = ReminderTimesRig.Case

    static func check(_ wanted: Case, now hour: Int = 10, sourceLocation: SourceLocation = #_sourceLocation) throws {
        let rig = try ReminderTimesRig(zone: "Asia/Tokyo", hour: hour)
        try rig.expect(wanted, sourceLocation: sourceLocation)
        let tomorrow = try rig.date(day: 15, hour: wanted.text.contains("午後3時") ? 15 : 12)
        try rig.expect(wanted, detected: [
            (["明日"], tomorrow), (["9時", "9时"], rig.date(day: 14, hour: 21)), (["10時", "10时"], rig.date(day: 14, hour: 22)),
        ], sourceLocation: sourceLocation)
    }

    @Test func nineInTheMorningIsNeverNineInTheEvening() throws {
        try Self.check(.at("午前9時 朝会", "朝会", 10, 15, 9))
        try Self.check(.at("午前9時 朝会", "朝会", 10, 14, 9), now: 8)
        try Self.check(.at("明日の午前9時 朝会", "朝会", 10, 15, 9))
    }

    @Test(arguments: [
        Case.at("明後日15時 歯医者", "歯医者", 10, 16, 15), .at("明日の午後3時に会議", "会議", 10, 15, 15),
        .at("来週の月曜日10時に定例", "定例", 10, 19, 10),
    ])
    func theTrialsSentences(_ wanted: Case) throws { try Self.check(wanted) }

    @Test(arguments: [
        Case.at("午前11時 面接", "面接", 10, 14, 11), .at("午後3時 会議", "会議", 10, 14, 15),
        .at("朝8時 ランニング", "ランニング", 10, 15, 8), .at("昼1時 ランチ", "ランチ", 10, 14, 13),
        .at("昼12時 ランチ", "ランチ", 10, 14, 12), .at("夕方5時 ジム", "ジム", 10, 14, 17),
        .at("夜8時 ゲーム", "ゲーム", 10, 14, 20), .at("今夜9時に電話", "電話", 10, 14, 21),
        .at("深夜1時 サーバー点検", "サーバー点検", 10, 15, 1), .at("夜中2時 サッカー観戦", "サッカー観戦", 10, 15, 2),
        .at("正午 ランチ", "ランチ", 10, 14, 12), .at("正午に昼食", "昼食", 10, 14, 12),
        .at("明日の朝8時 ランニング", "ランニング", 10, 15, 8), .at("明日の夜8時 ゲーム", "ゲーム", 10, 15, 20),
    ])
    func partsOfTheDay(_ wanted: Case) throws { try Self.check(wanted) }

    @Test(arguments: [
        Case.at("午後3時半 面談", "面談", 10, 14, 15, 30), .at("午後3時20分 面談", "面談", 10, 14, 15, 20),
        .at("15時 面談", "面談", 10, 14, 15), .at("15時30分 面談", "面談", 10, 14, 15, 30),
        .at("3時に面談", "面談", 10, 14, 15), .at("午後３時 面談", "面談", 10, 14, 15),
        .at("午後３時１５分 面談", "面談", 10, 14, 15, 15), .at("１５時 面談", "面談", 10, 14, 15),
        .at("午後三時 面談", "面談", 10, 14, 15), .at("午後三時半 面談", "面談", 10, 14, 15, 30),
        .at("十五時 面談", "面談", 10, 14, 15), .at("明日の午後四時半に面談", "面談", 10, 15, 16, 30),
    ])
    func hoursAndMinutes(_ wanted: Case) throws { try Self.check(wanted) }

    @Test(arguments: [
        Case.day("今日 買い物", "買い物", 10, 14), .day("明日 買い物", "買い物", 10, 15), .day("明後日 買い物", "買い物", 10, 16),
        .day("あさって 買い物", "買い物", 10, 16), .at("今日18時 ジム", "ジム", 10, 14, 18),
        .at("あさっての午後3時に会議", "会議", 10, 16, 15),
    ])
    func namedDays(_ wanted: Case) throws { try Self.check(wanted) }

    @Test(arguments: [
        Case.day("金曜 飲み会", "飲み会", 10, 16), .day("金曜日に飲み会", "飲み会", 10, 16), .day("月曜 飲み会", "飲み会", 10, 19),
        .day("今週金曜 飲み会", "飲み会", 10, 16), .day("今週の金曜日 飲み会", "飲み会", 10, 16),
        .day("来週の月曜日 飲み会", "飲み会", 10, 19), .day("来週金曜 飲み会", "飲み会", 10, 23),
        .day("再来週の水曜 健診", "健診", 10, 28), .at("金曜の夜8時に飲み会", "飲み会", 10, 16, 20),
        .at("再来週の水曜 午前11時 健診", "健診", 10, 28, 11),
    ])
    func weekdays(_ wanted: Case) throws { try Self.check(wanted) }

    @Test(arguments: [
        Case.day("10月20日 引っ越し", "引っ越し", 10, 20), .day("１０月２０日 引っ越し", "引っ越し", 10, 20),
        .day("十月二十日 引っ越し", "引っ越し", 10, 20), .day("3月2日 入学式", "入学式", 3, 2, year: 2027),
        .at("12月25日の午後6時 パーティー", "パーティー", 12, 25, 18), .day("来月3日 家賃の振り込み", "家賃の振り込み", 11, 3),
        .at("来月3日の午後2時 健診", "健診", 11, 3, 14),
    ])
    func datesOfAMonth(_ wanted: Case) throws { try Self.check(wanted) }

    @Test(arguments: [
        Case.at("30分後 ストレッチ", "ストレッチ", 10, 14, 10, 30), .at("2時間後に薬を飲む", "薬を飲む", 10, 14, 12),
        .at("三十分後 ストレッチ", "ストレッチ", 10, 14, 10, 30), .day("3日後 レポートを出す", "レポートを出す", 10, 17),
        .day("2週間後 健診に行く", "健診に行く", 10, 28), .day("2か月後 契約の更新", "契約の更新", 12, 14),
        .day("３日後 レポートを出す", "レポートを出す", 10, 17),
    ])
    func afterAWhile(_ wanted: Case) throws { try Self.check(wanted) }

    @Test(arguments: [
        Case.day("明日までにレポート", "レポート", 10, 15), .day("明日までレポート", "レポート", 10, 15),
        .at("午後3時までに銀行へ行く", "銀行へ行く", 10, 14, 15), .day("金曜までに報告書を出す", "報告書を出す", 10, 16),
        .day("10月20日までに申し込み", "申し込み", 10, 20), .at("午後3時の会議", "会議", 10, 14, 15),
        .day("明日の買い物", "買い物", 10, 15), .day("来月3日までに家賃の振り込み", "家賃の振り込み", 11, 3),
    ])
    func theTimesParticlesDontStayInTheTitle(_ wanted: Case) throws { try Self.check(wanted) }

    @Test(arguments: [
        Case.at("会議 明日の午後3時", "会議", 10, 15, 15), .at("田中さんと明日の午後3時に会議", "田中さんと会議", 10, 15, 15),
        .day("明日の母の誕生日", "母の誕生日", 10, 15), .day("明日 田中さんに電話", "田中さんに電話", 10, 15),
        .day("明日 2時間勉強する", "2時間勉強する", 10, 15), .day("明日 朝食を買う", "朝食を買う", 10, 15),
        .at("明日の午後3時 駅まで迎えに行く", "駅まで迎えに行く", 10, 15, 15),
    ])
    func theRestOfTheTitleStaysAsWritten(_ wanted: Case) throws { try Self.check(wanted) }

    @Test(arguments: [
        "牛乳を買う", "時計を買う", "2時間の会議", "30分のストレッチ", "十分に準備する", "10月号の雑誌を買う", "朝食を作る", "夜食を買う", "昼寝をする",
        "朝日新聞を読む", "明日香さんに電話", "今日子さんに電話", "日曜大工の道具を買う",
    ])
    func aWordThatOnlyLooksLikeATimeStays(_ text: String) throws {
        try ReminderTimesRig(zone: "Asia/Tokyo").expectUndated(text)
    }

    @Test(arguments: [
        Case.at("下午3时开会", "开会", 10, 14, 15), .at("下午3時開會", "開會", 10, 14, 15), .at("上午9時開會", "開會", 10, 15, 9),
        .at("下周一上午10点开会", "开会", 10, 19, 10), .at("下週一上午10點開會", "開會", 10, 19, 10),
        .at("晚上8点看电影", "看电影", 10, 14, 20), .at("晚上8點看電影", "看電影", 10, 14, 20),
        .at("30分钟后关火", "关火", 10, 14, 10, 30), .at("兩小時後開會", "開會", 10, 14, 12),
        .day("3日后交报告", "交报告", 10, 17), .day("3日後交報告", "交報告", 10, 17), .day("15日交房租", "交房租", 10, 15),
        .day("下个月3号交房租", "交房租", 11, 3), .day("下個月3號交房租", "交房租", 11, 3),
        .at("in 30 minutes check the oven", "check the oven", 10, 14, 10, 30), .at("call Bob at 3", "call Bob", 10, 14, 15),
        .day("pay rent on the 15th", "pay rent", 10, 15),
    ])
    func chineseAndEnglishReadAsBefore(_ wanted: Case) throws {
        try ReminderTimesRig(zone: "Asia/Tokyo").expect(wanted)
    }

    @Test func whatTheDetectorFindsInChineseAndEnglishStillCounts() throws {
        let rig = try ReminderTimesRig(zone: "Asia/Tokyo")
        let atThree = try rig.date(day: 15, hour: 15), noon = try rig.date(day: 15, hour: 12)
        try rig.expect(.at("明天下午3点给张三打电话", "给张三打电话", 10, 15, 15), detected: [(["明天下午3点"], atThree)])
        try rig.expect(.at("明天下午3點開會", "開會", 10, 15, 15), detected: [(["明天下午3點", "明天下午3点"], atThree)])
        try rig.expect(.at("明日下午3點開會", "開會", 10, 15, 15), detected: [(["明日下午3點", "明日下午3点"], atThree)])
        try rig.expect(.day("明日交报告", "交报告", 10, 15), detected: [(["明日"], noon)])
        try rig.expect(.day("10月15日交房租", "交房租", 10, 15), detected: [(["10月15日"], noon)])
        try rig.expect(.at("call Bob tomorrow at 3pm", "call Bob", 10, 15, 15), detected: [(["tomorrow at 3pm"], atThree)])
    }

    @Test(arguments: ["买牛奶", "買牛奶", "朝阳公园跑步", "朝陽公園跑步", "买3斤苹果", "3号线换乘", "buy milk"])
    func chineseAndEnglishWithoutATimeStayWithoutOne(_ text: String) throws {
        try ReminderTimesRig(zone: "Asia/Tokyo").expectUndated(text)
    }
}

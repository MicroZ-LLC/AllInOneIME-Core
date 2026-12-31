import Foundation
import Testing
@testable import AllInOneIMECore

struct KoreanReminderTimesAcceptanceTests {
    typealias Case = ReminderTimesRig.Case

    static func check(_ wanted: Case, sourceLocation: SourceLocation = #_sourceLocation) throws {
        let rig = try ReminderTimesRig(zone: "Asia/Seoul")
        try rig.expect(wanted, sourceLocation: sourceLocation)
        try rig.expect(wanted, detected: [(["내일"], rig.date(day: 15, hour: 12))], sourceLocation: sourceLocation)
    }

    @Test func tomorrowAtThreeInTheAfternoon() throws {
        try Self.check(.at("내일 오후 3시 회의", "회의", 10, 15, 15))
    }

    @Test(arguments: [
        Case.at("오전 11시 면접", "면접", 10, 14, 11), .at("오전 9시 조회", "조회", 10, 15, 9),
        .at("오후 3시 회의", "회의", 10, 14, 15), .at("오후 12시 회의", "회의", 10, 14, 12),
        .at("아침 8시 운동", "운동", 10, 15, 8), .at("저녁 7시 운동", "운동", 10, 14, 19),
        .at("밤 9시 영화", "영화", 10, 14, 21), .at("밤 12시 마감", "마감", 10, 15, 0),
        .at("새벽 2시 축구 보기", "축구 보기", 10, 15, 2), .at("낮 1시 미팅", "미팅", 10, 14, 13),
        .at("낮 12시 점심 약속", "점심 약속", 10, 14, 12),
        .at("정오에 점심 약속", "점심 약속", 10, 14, 12), .at("자정에 서버 점검", "서버 점검", 10, 15, 0),
        .at("내일 아침 8시 운동", "운동", 10, 15, 8), .at("내일 저녁 7시 가족 모임", "가족 모임", 10, 15, 19),
    ])
    func partsOfTheDay(_ wanted: Case) throws { try Self.check(wanted) }

    @Test(arguments: [
        Case.at("오후 3시 반 회의", "회의", 10, 14, 15, 30), .at("오후 3시 20분 회의", "회의", 10, 14, 15, 20),
        .at("15시 회의", "회의", 10, 14, 15), .at("15시 30분 회의", "회의", 10, 14, 15, 30),
        .at("3시 회의", "회의", 10, 14, 15), .at("내일 오후 4시 반 회의", "회의", 10, 15, 16, 30),
    ])
    func hoursAndMinutes(_ wanted: Case) throws { try Self.check(wanted) }

    static let nativeHours = [
        ("한", 13), ("두", 14), ("세", 15), ("네", 16), ("다섯", 17), ("여섯", 18), ("일곱", 19), ("여덟", 20), ("아홉", 21),
        ("열", 22), ("열한", 23), ("열두", 12),
    ]

    @Test(arguments: nativeHours)
    func nativeNumerals(word: String, hour: Int) throws {
        try Self.check(.at("오후 \(word) 시 회의", "회의", 10, 14, hour))
        try Self.check(.at("내일 오후 \(word) 시 반에 회의", "회의", 10, 15, hour, 30))
    }

    @Test(arguments: [
        Case.day("오늘 장보기", "장보기", 10, 14), .day("내일 장보기", "장보기", 10, 15),
        .day("모레 장보기", "장보기", 10, 16), .day("글피 장보기", "장보기", 10, 17),
        .at("오늘 저녁 7시 운동", "운동", 10, 14, 19), .at("모레 오전 11시 치과", "치과", 10, 16, 11),
        .at("글피 오후 2시 치과", "치과", 10, 17, 14),
    ])
    func namedDays(_ wanted: Case) throws { try Self.check(wanted) }

    @Test(arguments: [
        Case.day("금요일 회식", "회식", 10, 16), .day("월요일 회식", "회식", 10, 19),
        .day("이번 주 금요일 회식", "회식", 10, 16), .day("다음 주 월요일 회식", "회식", 10, 19),
        .day("다음 주 금요일 회식", "회식", 10, 23), .at("금요일 오후 6시 회식", "회식", 10, 16, 18),
        .at("다음 주 월요일 오전 10시 주간 회의", "주간 회의", 10, 19, 10),
    ])
    func weekdays(_ wanted: Case) throws { try Self.check(wanted) }

    @Test(arguments: [
        Case.day("10월 20일 이사", "이사", 10, 20), .day("3월 2일 입학식", "입학식", 3, 2, year: 2027),
        .at("12월 25일 오후 6시 파티", "파티", 12, 25, 18), .day("다음 달 3일 월세 보내기", "월세 보내기", 11, 3),
        .at("다음 달 3일 오후 2시 검진", "검진", 11, 3, 14),
    ])
    func datesOfAMonth(_ wanted: Case) throws { try Self.check(wanted) }

    @Test(arguments: ["뒤", "후"])
    func afterAWhile(word: String) throws {
        try Self.check(.at("30분 \(word) 스트레칭", "스트레칭", 10, 14, 10, 30))
        try Self.check(.at("2시간 \(word) 약 먹기", "약 먹기", 10, 14, 12))
        try Self.check(.day("3일 \(word) 제출", "제출", 10, 17))
        try Self.check(.day("2주 \(word) 검진", "검진", 10, 28))
        try Self.check(.day("3개월 \(word) 재계약", "재계약", 1, 14, year: 2027))
    }

    @Test(arguments: [
        Case.at("내일 오후 3시에 회의", "회의", 10, 15, 15), .at("내일 오후 3시의 회의", "회의", 10, 15, 15),
        .at("오후 5시까지 은행 가기", "은행 가기", 10, 14, 17), .day("내일까지 보고서 제출", "보고서 제출", 10, 15),
        .day("내일의 회의 준비", "회의 준비", 10, 15), .day("금요일에 치과", "치과", 10, 16),
        .day("다음 주 월요일까지 보고서 제출", "보고서 제출", 10, 19), .day("10월 20일에 이사", "이사", 10, 20),
        .day("다음 달 3일까지 월세 보내기", "월세 보내기", 11, 3), .at("30분 뒤에 스트레칭", "스트레칭", 10, 14, 10, 30),
    ])
    func theTimesParticlesDontStayInTheTitle(_ wanted: Case) throws { try Self.check(wanted) }

    @Test(arguments: [
        Case.at("회의 내일 오후 3시", "회의", 10, 15, 15), .at("엄마에게 전화하기 내일 저녁 7시에", "엄마에게 전화하기", 10, 15, 19),
        .at("김대리와 내일 오후 3시에 회의", "김대리와 회의", 10, 15, 15),
    ])
    func theTimeMayStandAnywhere(_ wanted: Case) throws { try Self.check(wanted) }

    @Test(arguments: [
        Case.day("내일 병원에 전화", "병원에 전화", 10, 15), .day("내일 시장 가기", "시장 가기", 10, 15),
        .day("내일 엄마의 생일", "엄마의 생일", 10, 15), .day("내일 3시간 공부", "3시간 공부", 10, 15),
        .at("내일 오후 3시 학교에서 집까지 걷기", "학교에서 집까지 걷기", 10, 15, 15),
    ])
    func theRestOfTheTitleStaysAsWritten(_ wanted: Case) throws { try Self.check(wanted) }

    @Test(arguments: [
        "우유 사기", "시장 가기", "2시간 회의", "30분 운동", "한시적 할인 확인", "10월호 잡지 사기", "낮잠 자기", "밤하늘 사진 찍기", "아침밥 먹기",
    ])
    func aWordThatOnlyLooksLikeATimeStays(_ text: String) throws {
        try ReminderTimesRig(zone: "Asia/Seoul").expectUndated(text)
    }
}

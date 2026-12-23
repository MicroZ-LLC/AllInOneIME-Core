import Testing
@testable import AllInOneIMECore
import AllInOneIMETestSupport

@Suite(.serialized)
struct AutocompleteScriptAcceptanceTests {
    typealias Form = AutocompleteForm
    typealias Said = AutocompleteOwnTaskAcceptanceTests.Said

    static func expect(_ said: Said, _ shown: String, sourceLocation: SourceLocation = #_sourceLocation) async throws {
        try await Form.expect(said.answer, shown, before: said.before, sourceLocation: sourceLocation)
        try await Form.expect(Form.marked(said.answer), shown, before: said.before, sourceLocation: sourceLocation)
    }

    static let korean = [
        Said("저도 회의에 참석할게요", " 그럼 내일 봬요."), Said("보고서는 오늘", " 저녁까지 보내 드릴게요."),
        Said("이번 주말에 시간이", " 되시면 같이 식사해요."),
    ]

    @Test(arguments: korean)
    func aKoreanAnswerKeepsTheSpaceInFront(_ said: Said) async throws {
        try await Self.expect(said, said.answer)
        #expect(try await Form.offeredOnDevice(said.answer, before: said.before) == said.answer)
    }

    @Test func theRestOfAKoreanWordGoesRightBehindIt() async throws {
        try await Self.expect(Said("내일 회의에 참석할", "게요."), "게요.")
    }

    static let longKorean = [
        (Said("이번 주 회의는", " 수요일 오후 세 시로 옮기고 자료는 제가 미리 정리해서 모두에게 보내 드리도록 하겠습니다"),
         " 수요일 오후 세 시로 옮기고 자료는 제가 미리 정리해서"),
        (Said("보내 주신 자료는", " 다음 주 월요일 오전까지 검토한 다음 의견을 정리해서 다시 메일로 보내 드리겠습니다"),
         " 다음 주 월요일 오전까지 검토한 다음 의견을 정리해서 다시"),
        (Said("답장이", " 너무 늦어서 죄송하지만 오늘 저녁까지는 꼭 마무리해서 공유 폴더에 올려 두겠습니다"),
         " 너무 늦어서 죄송하지만 오늘 저녁까지는 꼭 마무리해서 공유"),
    ]

    @Test(arguments: longKorean)
    func aLongKoreanAnswerIsCutAtASpace(_ said: Said, _ shown: String) async throws {
        try await Self.expect(said, shown)
    }

    static let withoutSpace = [
        (Said("这周五晚上我们", " 一起去吃火锅吧？"), "一起去吃火锅吧？"),
        (Said("明日の会議の件ですが", " よろしくお願いします。"), "よろしくお願いします。"),
        (Said("会议通知：", "因为明天的会议改到下午三点所以我们需要提前把资料准备好并且发给所有参加会议的同事"),
         "因为明天的会议改到下午三点所以我们需要提前把资料准"),
        (Said("お知らせですが", "来週の会議は水曜日の午後三時に変更になりましたので資料を事前に準備して全員に送ってください"),
         "来週の会議は水曜日の午後三時に変更になりましたので"),
    ]

    @Test(arguments: withoutSpace)
    func aChineseOrJapaneseAnswerIsReadAsBefore(_ said: Said, _ shown: String) async throws {
        try await Self.expect(said, shown)
    }

    static let vowelSignFirst = [Said("मैं यह काम कर", "ूँगा।"), Said("ฉันจะท", "ำงานนี้ให้เสร็จ")]

    @Test(arguments: vowelSignFirst)
    func anAnswerThatBeginsWithAVowelSignComesThrough(_ said: Said) async throws {
        try await Self.expect(said, said.answer)
        for pieces in [[Form.opening, said.answer, Form.closing], [Form.opening + said.answer, Form.closing]] {
            #expect(try await Form.offered(pieces, before: said.before) == said.answer, "\(pieces)")
        }
    }

    @Test(arguments: vowelSignFirst, AutocompleteThoughtAcceptanceTests.thoughts)
    func aVowelSignRightBehindAThoughtKeepsTheAnswer(_ said: Said, _ thought: String) async throws {
        try await Self.expect(Said(said.before, thought + said.answer), said.answer)
    }

    @Test(arguments: [korean[0]] + vowelSignFirst)
    func inAFieldItGoesInAsItShows(_ said: Said) async {
        await withInterfaceLanguage("en") {
            for answer in [Form.marked(said.answer), AutocompleteThoughtAcceptanceTests.thoughts[1] + said.answer] {
                Form.expectInAField(answer, said.answer, before: said.before)
            }
        }
    }
}

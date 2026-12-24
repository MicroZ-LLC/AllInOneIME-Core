import Foundation
import Testing
@testable import AllInOneIMECore
import AllInOneIMETestSupport

@Suite(.serialized, FrontContextOn())
struct AutocompleteQuestionWordAcceptanceTests {
    struct Case: Sendable, CustomTestStringConvertible {
        var before: String
        var plain: String
        var question: String
        var testDescription: String { before }
    }

    static let chinese: [Case] = [
        Case(before: "你觉得什么", plain: "都可以。", question: "时候合适？"),
        Case(before: "明天谁", plain: "来开会。", question: "来开会？"),
        Case(before: "我们在哪", plain: "里见面。", question: "里见面？"),
        Case(before: "明天几", plain: "点开始。", question: "点开始？"),
        Case(before: "这个要多少", plain: "钱才行。", question: "钱一个？"),
        Case(before: "这件事怎么", plain: "做都行。", question: "做才好？"),
        Case(before: "你明天来吗", plain: "我等你。", question: "，几点到？"),
        Case(before: "那你们呢", plain: "我先走了。", question: "，也一起去？"),
    ]

    static let words = ["what", "who", "where", "when", "why", "how", "which", "did", "do", "does", "is", "are", "have", "has"]
    static let english: [Case] = words.flatMap { word in
        [word, word.capitalized, "  " + word.capitalized].map { Case(before: $0 + " the others", plain: " there tomorrow.", question: " there tomorrow?") }
    }

    @Test(arguments: chinese + english)
    func r9a_afterAQuestionWordOnlyAQuestionIsShown(_ item: Case) {
        #expect(Autocomplete.trimmed(item.plain, before: item.before, onDevice: true) == nil, "\(item.before)|\(item.plain)")
        #expect(Autocomplete.trimmed(item.question, before: item.before, onDevice: true) == item.question, "\(item.before)|\(item.question)")
        #expect(Autocomplete.trimmed(item.plain, before: item.before) == item.plain, "a cloud's answer is as today")
    }

    @Test(arguments: [("你什么时候", "有空?"), ("What time do you", " want to meet？")])
    func r9a_bothQuestionMarksCount(_ before: String, _ answer: String) {
        #expect(Autocomplete.trimmed(answer, before: before, onDevice: true) == answer)
    }

    @Test(arguments: [
        "Whatever the others", "Island life with the others", "Doing it with the others", "Hash the others", "Area of the others",
        "I know what the others", "We did it for the others", "What time is it?\nI think the others",
    ])
    func r9a_otherEnglishLinesAreAsToday(_ before: String) {
        #expect(Autocomplete.trimmed(" there tomorrow.", before: before, onDevice: true) == " there tomorrow.")
    }

    @Test(arguments: ["你什么时候来？\n我明天", "明天我们"])
    func r9a_otherChineseLinesAreAsToday(_ before: String) {
        #expect(Autocomplete.trimmed("有空。", before: before, onDevice: true) == "有空。")
    }

    @Test func r9a_onThisMacNothingShowsAndTheCloudIsAsBefore() async {
        await withInterfaceLanguage("en") {
            CloudAutocomplete.onMac {
                let local = CloudAutocompleteRig(AutocompleteChatSend.config { $0.provider = .apple }, key: nil)
                local.write("When are you coming")
                #expect(local.model.requests.count == 1 && local.host.ghost == nil && local.host.noticeAlone == nil)
                let cloud = CloudAutocompleteRig()
                cloud.write("When are you coming")
                #expect(cloud.requests.count == 1 && cloud.host.ghost == " tomorrow at noon.")
            }
        }
    }
}

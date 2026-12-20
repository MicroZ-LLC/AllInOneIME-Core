import Foundation
import Testing
@testable import AllInOneIMECore
import AllInOneIMETestSupport

@Suite
struct FrontPointerXiaAcceptanceTests {
    typealias Cases = FrontPointerAcceptanceTests.Cases

    static func expectPoints(_ cases: Cases, final: Bool = true, converts: Bool = false,
                             sourceLocation: SourceLocation = #_sourceLocation) {
        FrontPointerAcceptanceTests.expectPoints(cases, final: final, converts: converts, sourceLocation: sourceLocation)
    }

    static func expectNeverPoints(_ cases: Cases, sourceLocation: SourceLocation = #_sourceLocation) {
        for final in [true, false] {
            for converts in [false, true] {
                for (language, texts) in cases {
                    for text in texts {
                        #expect(!FrontPointer.points(at: text, final: final, converts: converts),
                                "\(language): \(text.debugDescription) points (final: \(final), converts: \(converts))",
                                sourceLocation: sourceLocation)
                    }
                }
            }
        }
    }

    static let verbXiaThis: Cases = [
        ("spec", ["总结下这个", "翻译下这个", "看下这个", "帮我看下这个", "帮忙看下这个", "改下这个", "检查下这个", "回下这个"]),
        ("zh-Hant", ["總結下這個", "翻譯下這個"]),
    ]

    @Test func point1_bareXiaBetweenARequestVerbAndADemonstrativePoints() {
        Self.expectPoints(Self.verbXiaThis)
    }

    @Test func point1_withAPoliteWordBeforeOrAParticleAfter() {
        Self.expectPoints([
            ("before", ["帮我总结下这个", "给我翻译下这个", "麻烦看下这个", "请检查下这个", "请总结下这个"]),
            ("after", ["总结下这个吧", "看下这个呗", "翻译下这个吧", "回下这个呗"]),
            ("both", ["帮我看下这个吧", "麻烦总结下这个呗"]),
        ])
    }

    @Test func point1_theSameAnswerAsWithYixia() {
        let pairs: [(xia: String, yixia: String)] = [
            ("总结下这个", "总结一下这个"), ("翻译下这个", "翻译一下这个"), ("看下这个", "看一下这个"),
            ("改下这个", "改一下这个"), ("检查下这个", "检查一下这个"), ("帮我看下这个", "帮我看一下这个"),
            ("总结下这个吧", "总结一下这个吧"), ("總結下這個", "總結一下這個"),
        ]
        for (xia, yixia) in pairs {
            #expect(FrontPointer.points(at: yixia), "the premise: \(yixia.debugDescription) doesn't point")
            #expect(FrontPointer.points(at: xia) == FrontPointer.points(at: yixia),
                    "\(xia.debugDescription): \(FrontPointer.points(at: xia)); \(yixia.debugDescription): \(FrontPointer.points(at: yixia))")
        }
    }

    @Test func point1_pointsWhileTyping() {
        Self.expectPoints([("spec", ["总结下这个", "翻译下这个", "看下这个", "帮我看下这个"]), ("zh-Hant", ["總結下這個"])],
                          final: false)
    }

    @Test func point2_bareXiaBeforeAboveOrTheAbovePoints() {
        Self.expectPoints([
            ("spec", ["解释下上面", "翻译下上面", "总结下以上"]),
            ("zh-Hans", ["帮我总结下上面", "翻译下上面吧", "总结下以上吧"]),
        ])
    }

    @Test func point2_theSameAnswerAsWithYixia() {
        let pairs: [(xia: String, yixia: String)] = [
            ("解释下上面", "解释一下上面"), ("翻译下上面", "翻译一下上面"), ("总结下以上", "总结一下以上"),
            ("看下上面", "看一下上面"), ("检查下上面", "检查一下上面"), ("回下上面", "回一下上面"),
        ]
        for (xia, yixia) in pairs {
            #expect(FrontPointer.points(at: xia) == FrontPointer.points(at: yixia),
                    "\(xia.debugDescription): \(FrontPointer.points(at: xia)); \(yixia.debugDescription): \(FrontPointer.points(at: yixia))")
        }
    }

    @Test func point3_aDemonstrativeFirstThenAVerbAndXiaOrYixiaPoints() {
        Self.expectPoints([
            ("spec", ["这个总结下", "这个总结一下", "这个看下", "这个回一下", "上面翻译下", "这个总结一下吧"]),
            ("zh-Hans", ["这些翻译一下", "这些看下", "以上总结下", "以上翻译一下", "这个检查下呗", "上面解释一下吧"]),
        ])
    }

    @Test func point3_theSameInTraditionalCharacters() {
        Self.expectPoints([("zh-Hant", ["這個總結下", "這個總結一下", "這些翻譯一下"])])
    }

    @Test func point3_otherwiseDoesNotPoint() {
        Self.expectNeverPoints([
            ("spec", ["这个总结", "这个总结了一下", "这个翻译不对"]),
            ("no request verb", ["这个吃一下", "这些放一下"]),
            ("two verbs", ["这个总结翻译一下"]),
        ])
    }

    @Test func point4_xiaAsAnOrdinaryWordDoesNotPoint() {
        Self.expectNeverPoints([
            ("spec", ["这个放在桌子下", "我想下这个单", "我想下这个", "下这个", "放下这个", "写下这个", "这个往下", "总结下面",
                      "下面的"]),
            ("zh-Hans", ["这个放下"]),
        ])
    }

    @Test func point5_aVerbAloneDoesNotPoint() {
        Self.expectNeverPoints([("spec", ["总结下", "总结一下"])])
    }

    @Test func point6_xiaBeforeThisFilePointsAsDownloadThisFileDoes() {
        #expect(FrontPointer.points(at: "下载这个文件"), "the premise: \"下载这个文件\" doesn't point")
        #expect(FrontPointer.points(at: "下这个文件"), "\"下这个文件\" doesn't point")
        #expect(!FrontPointer.points(at: "下这个"), "\"下这个\" points")
    }

    @Test func point8_japaneseChottoAndKoreanJomBeforeARequestPoint() {
        Self.expectPoints([
            ("spec ja", ["これちょっと要約して", "これをちょっと要約して"]),
            ("spec ko", ["이거 좀 요약해줘", "이것 좀 번역해줘"]),
            ("ja", ["これちょっと翻訳して"]),
            ("ko", ["이거 좀 번역해줘"]),
        ])
    }

    @Test func point8_japaneseChottoAndKoreanJomWithoutARequestDoNotPoint() {
        Self.expectNeverPoints([
            ("spec ja", ["これちょっと高い"]),
            ("spec ko", ["이거 좀 이상해", "이거 좀"]),
            ("ko", ["이거 좀 비싸"]),
        ])
    }

    @Test func point9_convertsTheXiaFormsDoNotPointAsWithYixia() {
        let pairs: [(xia: String, yixia: String)] = [("这个翻译下", "这个翻译一下"), ("翻译下这个", "翻译一下这个")]
        for (xia, yixia) in pairs {
            #expect(!FrontPointer.points(at: yixia, converts: true), "the premise: \(yixia.debugDescription) points for converts")
            #expect(!FrontPointer.points(at: xia, converts: true), "\(xia.debugDescription) points for converts")
            #expect(!FrontPointer.points(at: xia, final: false, converts: true),
                    "\(xia.debugDescription) points for converts while typing")
        }
    }

    @Test func point10_whatPointedWithYixiaStillPoints() {
        Self.expectPoints([
            ("spec", ["总结一下这个", "总结一下上面", "把这个总结一下"]),
            ("zh-Hans", ["翻译一下这个", "改一下这个", "读一下这个"]),
        ])
    }
}

@Suite(.serialized, FrontContextOn())
struct FrontContextXiaAcceptanceTests {
    typealias Suite = FrontContextAcceptanceTests
    typealias Field = FrontContextAcceptanceTests.Field
    typealias Shell = FrontContextAcceptanceTests.Shell
    typealias Follows = FrontContextFollowsTextAcceptanceTests
    typealias Revision5 = FrontContextRevision5AcceptanceTests
    typealias Request = FrontContextRevision5AcceptanceTests.Request

    @Test func point7_summarizeXiaThisReadsTheWindowAndAskAISendsIt() async {
        guard let sent = await AskRowsRig.expectSecondFirstAndSent(Request("", "总结下这个", pinyin: "zongjiexiazhege")) else { return }
        #expect(sent.contains("总结"), "the request itself isn't in what was sent: \(sent)")
    }

    @Test func point4_putThisDownThroughOneAtIsAsBefore() async {
        await AskRowsRig.expectUsualOrder(Request("", "放下这个", pinyin: "fangxiazhege"))
    }

    @Test(arguments: [Request("translate", "这个翻译下", pinyin: "zhegefanyixia"),
                      Request("translate", "翻译下这个", pinyin: "fanyixiazhege")])
    func point9_translateTheXiaFormsTranslatesTheTypedText(request: Request) async {
        await Revision5.expectAsBeforeTheFeature(request)
    }
}

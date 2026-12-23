import Foundation
import Testing
@testable import AllInOneIMECore
import AllInOneIMETestSupport

@Suite(.serialized)
struct MixedSpacingCodeLineAcceptanceTests {
    struct Line: Sendable, CustomTestStringConvertible {
        var start: String
        var chinese: String
        var testDescription: String {
            let text = start + chinese
            return text.count > 60 ? "\(text.prefix(30))… of \(text.count) characters" : text
        }

        init(_ start: String, _ chinese: String) { (self.start, self.chinese) = (start, chinese) }
    }

    static let code = [
        Line("let greeting = \"", "你好"), Line("const title = \"", "标题"), Line("echo \"", "你好"), Line("SELECT * FROM ", "用户"),
        Line("name = '", "张三"), Line("self.title = \"", "标题"), Line("    x += \"", "你"), Line("title := \"", "标题"),
        Line("UPDATE ", "用户"), Line("print \"", "你好"),
    ]

    static let ordinary = [
        Line("a = \"b\" + \"", "你好"), Line("他说 \"", "你好"), Line("The title is \"", "你好"), Line("我们用 = \"", "你"),
        Line("Update the ", "文档"), Line("Select ", "用户"), Line("printing \"", "你好"), Line("name: ", "你好"),
        Line("", "今天我们讨论"), Line("E = ", "你好"), Line("answer = \"你好\" ", "然后"),
    ]

    static let markdown = [
        Line("# ", "我们用"), Line("## ", "我们用"), Line("###### ", "我们用"), Line("* ", "我们用"), Line("> ", "我们用"), Line("  * ", "我们用"),
    ]

    static let hashtagsAndNames = [Line("#", "我们用"), Line("看这里 #", "我们用"), Line("@", "小王"), Line("看这里 @", "小王")]

    static let fullOfSigns = [Line("if (x) { ", "你"), Line("a = b; ", "你")]

    static func field(_ document: String) -> FakeHost {
        let file = TestScratch.temporary("mixed-spacing-code-\(UUID().uuidString).json")
        let learned = LearnedStore(file: file, autocomplete: AutocompleteStore(), temperature: TemperatureSupport(file: nil))
        for _ in 0..<MixedSpacingHabit.toStart { learned.mixedSpacing(.spacedByUser) }
        let engine = FakeEngine()
        engine.dictionary = ["bedrock": ["Bedrock"], "de": ["的"]]
        let host = AutoLanguageRig(start: .chinese, englishWords: [], learned: learned).field(app: AutoLanguageApps.chat, engine: engine)
        host.document = document
        return host
    }

    static func type(_ text: String, in host: FakeHost) {
        for character in text {
            let key = character == " " ? FakeHost.space : KeyEvent(keyCode: 0, characters: String(character))
            host.press(key, with: host.context(wantedFor: key))
        }
    }

    static func after(_ document: String, _ typed: String) -> String {
        let host = field(document)
        type(typed, in: host)
        return host.document
    }

    @Test(arguments: code)
    func inALineOfCodeALatinWordAfterChineseGetsNoSpace(_ line: Line) {
        let before = line.start + line.chinese
        #expect(Self.after(before, "bedrock ") == before + "Bedrock")
    }

    @Test(arguments: code)
    func inALineOfCodeAChineseWordAfterLatinGetsNoSpace(_ line: Line) {
        #expect(Self.after(line.start, "bedrock de ") == line.start + "Bedrock的")
    }

    @Test(arguments: ordinary)
    func inOrdinaryTextALatinWordAfterChineseGetsItsSpace(_ line: Line) {
        let before = line.start + line.chinese
        #expect(Self.after(before, "bedrock ") == before + " Bedrock")
    }

    @Test(arguments: ordinary)
    func inOrdinaryTextAChineseWordAfterLatinGetsItsSpace(_ line: Line) {
        #expect(Self.after(line.start, "bedrock de ") == line.start + "Bedrock 的")
    }

    @Test(arguments: code)
    func onlyTheLineOfTheCaretCounts(_ line: Line) {
        let above = line.start + line.chinese + "\n我们用"
        #expect(Self.after(above, "bedrock de ") == above + " Bedrock 的")
        let below = "我们用 Bedrock 的\n" + line.start + line.chinese
        #expect(Self.after(below, "bedrock de ") == below + "Bedrock的")
    }

    @Test(arguments: [10, 100, 180])
    func aStringStillOpenIsCodeAsItGrows(_ length: Int) {
        let line = "let text = \"" + String(repeating: "好", count: length)
        #expect(Self.after(line, "bedrock ").hasSuffix("好Bedrock"), "an open string of \(length) characters")
    }

    @Test(arguments: [10, 100, 180, 250, 1_000])
    func aStringClosedBeforeTheCaretIsNoCodeHoweverLongItWas(_ length: Int) {
        let line = "let text = \"" + String(repeating: "好", count: length) + "\" 然后"
        #expect(Self.after(line, "bedrock ").hasSuffix("然后 Bedrock"), "a closed string of \(length) characters")
    }

    @Test(arguments: markdown)
    func aHeadingAListAndAQuotationInMarkdownAreOrdinaryText(_ line: Line) {
        let before = line.start + line.chinese
        #expect(Self.after(before, "bedrock ") == before + " Bedrock")
        #expect(Self.after(line.start, "bedrock de ") == line.start + "Bedrock 的")
    }

    @Test(arguments: hashtagsAndNames)
    func aHashtagKeepsItsSpacingAsANameDoes(_ line: Line) {
        let before = line.start + line.chinese
        #expect(Self.after(before, "bedrock ") == before + "Bedrock")
        #expect(Self.after(line.start, "bedrock de ") == line.start + "Bedrock的")
        #expect(Self.after(before + " 我们用", "bedrock ") == before + " 我们用 Bedrock", "the words after it")
    }

    @Test(arguments: fullOfSigns)
    func aLineFullOfSignsIsCodeFromTwoSignsOn(_ line: Line) {
        let before = line.start + line.chinese
        #expect(Self.after(before, "bedrock ") == before + "Bedrock")
        #expect(Self.after(line.start, "bedrock de ") == line.start + "Bedrock的")
    }

    @Test(arguments: [
        Line("print(\"", "你好"), Line("console.log(\"", "你好"), Line("let title: String = \"", "标题"), Line("title: str = \"", "标题"),
        Line("title = \"it's ", "标题"), Line("select * from ", "用户"),
    ])
    func aStringPrintedInBracketsOrGivenItsTypeOrWithAnApostropheAndAQueryInSmallLettersAreCodeToo(_ line: Line) {
        let before = line.start + line.chinese
        #expect(Self.after(before, "bedrock ") == before + "Bedrock")
        #expect(Self.after(line.start, "bedrock de ") == line.start + "Bedrock的")
    }

    static let longLines: [Line] = [
        Line("let text = \"", String(repeating: "好", count: 5_000)), Line(String(repeating: "word ", count: 1_000), "你好"),
        Line(String(repeating: "a", count: 5_000), "你好"), Line(String(repeating: " ", count: 5_000), "你好"),
        Line(String(repeating: "a = ", count: 1_250), "你好"), Line(String(repeating: "a.b ", count: 1_250) + "= \"", "你好"),
        Line("SELECT " + String(repeating: "x, ", count: 1_700) + "FROM ", "用户"), Line("", String(repeating: "今天开会", count: 1_250)),
    ]

    static func cost(_ line: Line) -> Double {
        let text = line.start + line.chinese, host = field(text)
        return (0..<5).map { _ in
            host.document = text
            return Timing.cpuSeconds {
                type("bedrock ", in: host)
                for _ in 0..<8 { _ = MixedSpacing.isEdge(before: text, afterEnglishPick: false, picked: "Bedrock") }
            }.seconds
        }.min() ?? 0
    }

    @Test func aLineOfFiveThousandCharactersDoesNotMakeAKeySlow() {
        let short = Self.cost(Line("", "今天我们讨论"))
        for line in Self.longLines {
            let long = Self.cost(line)
            #expect(long < short * 20 + 0.4, "eight keys: \(long) s behind \(line), \(short) s behind a short line")
        }
    }
}

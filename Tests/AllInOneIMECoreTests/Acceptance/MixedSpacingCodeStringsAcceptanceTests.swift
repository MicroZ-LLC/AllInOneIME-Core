import AllInOneIMETestSupport
import Foundation
import Testing
@testable import AllInOneIMECore

@Suite(.serialized)
struct MixedSpacingCodeStringsAcceptanceTests {
    static let code = [
        #"print("你好"#, "console.log('你好", #"System.out.println("你好"#, #"printf("你好"#, #"logger.info(level, "你好"#, #"return "你好"#,
        #"title: "你好"#, #"$name = "你好"#, "select * from t where name = '你好", "update users set name = '你好", "insert into t values ('你好",
    ]
    static let indented = code.map { "    " + $0 } + code.map { "我们用\n" + $0 }
    static let sentences = [
        "update 一下这个服务器上的", "select 一个合适的", "return 之后我们用", "OK (我们用", "我们用",
        "update users 之前我们用", "insert 一行到", "title 我们用", "print 出来的是",
    ]

    static func typed(_ letters: String, behind text: String) -> String {
        let file = TestScratch.temporary("mixed-spacing-code-\(UUID().uuidString).json")
        defer { try? FileManager.default.removeItem(at: file) }
        let learned = LearnedStore(file: file, autocomplete: AutocompleteStore(), temperature: TemperatureSupport(file: nil))
        for _ in 0..<MixedSpacingHabit.toStart { learned.mixedSpacing(.spacedByUser) }
        let engine = FakeEngine()
        engine.dictionary = ["bedrock": ["Bedrock"], "de": ["的"]]
        let field = AutoLanguageRig(start: .chinese, englishWords: [], learned: learned).field(engine: engine)
        field.document = text
        for word in letters.split(separator: " ") {
            field.type(String(word))
            field.press(FakeHost.space)
        }
        return field.document
    }

    @Test(arguments: code + indented)
    func insideAStringInCodeAnEnglishWordGetsNoSpace(_ text: String) {
        #expect(!MixedSpacing.isEdge(before: text, afterEnglishPick: false, picked: "Bedrock"), "\(text)")
        #expect(Self.typed("bedrock", behind: text) == text + "Bedrock")
    }

    @Test(arguments: code)
    func insideAStringInCodeChineseBehindAnEnglishWordGetsNoSpace(_ text: String) {
        #expect(!MixedSpacing.isEdge(before: text + "Bedrock", afterEnglishPick: true, picked: "的"), "\(text)")
        #expect(Self.typed("bedrock de", behind: text) == text + "Bedrock的")
    }

    @Test(arguments: sentences)
    func inASentenceAnEnglishWordGetsItsSpace(_ text: String) {
        #expect(MixedSpacing.isEdge(before: text, afterEnglishPick: false, picked: "Bedrock"), "\(text)")
        #expect(Self.typed("bedrock", behind: text) == text + " Bedrock")
        #expect(Self.typed("bedrock de", behind: text) == text + " Bedrock 的")
    }
}

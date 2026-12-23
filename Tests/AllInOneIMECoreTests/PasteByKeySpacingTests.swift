import Foundation
import Testing
@testable import AllInOneIMECore
import AllInOneIMETestSupport

struct PasteByKeySpacingTests {
    private static let commandV = KeyEvent(keyCode: 0x09, characters: "v", charactersIgnoringModifiers: "v", modifiers: .command)

    private struct Page {
        let field: FakeHost
        private let rig: AutoLanguageRig

        init() {
            let file = FileManager.default.temporaryDirectory.appendingPathComponent("paste-by-key-\(UUID().uuidString).json")
            let learned = LearnedStore(file: file, autocomplete: AutocompleteStore(), temperature: TemperatureSupport(file: nil))
            for _ in 0..<3 { learned.mixedSpacing(.spacedByUser) }
            rig = AutoLanguageRig(start: .chinese, englishWords: [], learned: learned)
            let engine = FakeEngine()
            engine.dictionary = ["women": ["我们"], "bedrock": ["Bedrock"]]
            field = rig.field(app: "com.apple.TextEdit", terminal: false, passwordField: false, engine: engine)
            field.readsWhatIsWanted = true
        }

        func pick(_ word: String) {
            for character in word { field.press(KeyEvent(keyCode: 0, characters: String(character))) }
            field.press(FakeHost.space)
        }

        func paste(_ text: String) {
            field.press(PasteByKeySpacingTests.commandV)
            field.document += text
        }
    }

    @Test(arguments: ["let x = foo(中", "https://example.com/文档"], [true, false])
    func aWordAfterCommandVGetsNoSpaceInCodeOrALink(_ pasted: String, afterWord: Bool) {
        let page = Page()
        if afterWord { page.pick("women"); page.field.press(FakeHost.enter); page.field.document += "\n" }
        let before = page.field.document
        page.paste(pasted)
        page.pick("bedrock")
        #expect(page.field.document == before + pasted + "Bedrock")
    }

    @Test func aWordAfterCommandVOfChineseGetsItsSpace() {
        let page = Page()
        page.paste("我们")
        page.pick("bedrock")
        #expect(page.field.document == "我们 Bedrock")
    }

    @Test(arguments: ["let x = foo(中", "https://example.com/文档"])
    func aPasteTheInputMethodIsNotToldAboutOverAnEnglishWordGetsNoSpace(_ pasted: String) {
        let page = Page()
        page.pick("women")
        page.pick("bedrock")
        page.field.document = pasted
        page.pick("bedrock")
        #expect(page.field.document == pasted + "Bedrock")
    }

    @Test func aFieldEmptiedWithoutAKeyStartsWithNoSpace() {
        let page = Page()
        page.pick("women")
        page.pick("bedrock")
        page.field.document = ""
        page.pick("bedrock")
        #expect(page.field.document == "Bedrock")
    }
}

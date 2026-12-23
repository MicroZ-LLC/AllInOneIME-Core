import Foundation
import Testing
@testable import AllInOneIMECore
import AllInOneIMETestSupport

private enum Tells: CaseIterable, Sendable { case text, caret, nothing }

private final class Page {
    let host: FakeHost
    let learned: LearnedStore
    private let tells: Tells
    private(set) var textReads = 0

    init(_ tells: Tells, spacesTyped: Int = MixedSpacingHabit.toStart, app: String = AutoLanguageApps.chat,
         terminal: Bool = false, passwordField: Bool = false) {
        self.tells = tells
        let file = TestScratch.temporary("mixed-spacing-caret-\(UUID().uuidString).json")
        learned = LearnedStore(file: file, autocomplete: AutocompleteStore(), temperature: TemperatureSupport(file: nil))
        for _ in 0..<spacesTyped { learned.mixedSpacing(.spacedByUser) }
        let engine = FakeEngine()
        engine.dictionary = ["women": ["我们"], "yong": ["用"], "de": ["的"], "bedrock": ["Bedrock"]]
        host = AutoLanguageRig(start: .chinese, englishWords: [], learned: learned)
            .field(app: app, terminal: terminal, passwordField: passwordField, engine: engine)
    }

    func type(_ text: String) {
        for character in text {
            let key = character == " " ? FakeHost.space : KeyEvent(keyCode: 0, characters: String(character))
            var context = host.context(wantedFor: key)
            if context.read.contains(.text) { textReads += 1 }
            if tells != .text { context.text = nil }
            if tells == .nothing { (context.selectedRange, context.beforeCaret) = (nil, .unknown) }
            host.press(key, with: context)
        }
    }
}

@Suite("Spaces between Chinese and English: what stands before the caret", .serialized)
struct MixedSpacingCaretTests {
    @Test(arguments: ["let x = foo(中", "https://example.com/文档", "/Users/a/文档", "@张三", "我们用 a@b.com的"])
    func noSpaceAfterWhatWasPasted(_ pasted: String) {
        for first in ["", "women "] {
            let page = Page(.text)
            page.type(first)
            page.host.document += (first.isEmpty ? "" : " ") + pasted
            let before = page.host.document
            page.type("bedrock ")
            #expect(page.host.document == before + "Bedrock")
        }
    }

    @Test func ordinaryPastedTextGetsItsSpace() {
        let page = Page(.text)
        page.host.document = "我们用"
        page.type("bedrock ")
        #expect(page.host.document == "我们用 Bedrock")
    }

    @Test(arguments: Tells.allCases)
    private func plainTypingIsSpacedWhateverTheFieldTells(_ tells: Tells) {
        let page = Page(tells)
        page.type("women yong bedrock de ")
        #expect(page.host.document == "我们用 Bedrock 的")
    }

    @Test func aCaretMovedByAPasteLeavesNothingKnown() {
        let page = Page(.caret)
        page.type("women ")
        page.host.document += "https://a.com/文档"
        page.type("bedrock de ")
        #expect(page.host.document == "我们https://a.com/文档Bedrock的")
    }

    @Test func aFragmentAfterAClickIsNotTheWholeText() {
        let page = Page(.nothing)
        page.host.send(.pointerDown)
        page.type("women bedrock ")
        #expect(page.host.document == "我们Bedrock")
        page.type(" women bedrock ")
        #expect(page.host.document == "我们Bedrock 我们 Bedrock")
    }

    @Test func aSpaceTypedAfterAPastedLinkIsNotCounted() {
        let page = Page(.text, spacesTyped: MixedSpacingHabit.toStart - 1)
        page.type("women ")
        page.host.document += "https://a.com/文档"
        page.type(" bedrock ")
        #expect(!page.learned.spacesMixedText)
        page.type(" women  bedrock ")
        #expect(page.learned.spacesMixedText)
    }

    @Test func oneReadAPickAndNoneWithoutTheHabit() {
        let page = Page(.text)
        page.type("women yong bedrock ")
        #expect(page.textReads == 3)
        let without = Page(.text, spacesTyped: 0)
        without.type("women yong bedrock ")
        #expect(without.textReads == 0)
    }

    @Test func theTextIsNotReadWhereNoSpaceIsAdded() {
        for page in [Page(.text, app: AutoLanguageApps.terminal, terminal: true), Page(.text, passwordField: true),
                     Page(.text, app: "com.apple.dt.Xcode")] {
            page.type("women bedrock ")
            #expect(page.textReads == 0 && page.host.document == "我们Bedrock")
        }
    }

    @Test func theTextReadIsNotKept() {
        let page = Page(.text)
        page.host.document = "我们用"
        page.type("bedrock ")
        #expect(page.host.session.fieldText == nil)
    }
}

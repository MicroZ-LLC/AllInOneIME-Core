import Foundation
import Testing
@testable import AllInOneIMECore
import AllInOneIMETestSupport

private let started = ["中英文之间以后自动加空格", "Now adding spaces between Chinese and English"]
private let stopped = ["中英文之间不再自动加空格", "Stopped adding spaces between Chinese and English"]

enum OnScreen079Tells: CaseIterable, Sendable { case text, caret, nothing }

private final class Page {
    let file = TestScratch.temporary("onscreen079-spacing-\(UUID().uuidString).json")
    let learned: LearnedStore
    let rig: AutoLanguageRig
    let field: FakeHost
    let tells: OnScreen079Tells
    private(set) var asked: FieldContext.Parts = []

    init(_ tells: OnScreen079Tells = .text, on: Bool = true, app: String = AutoLanguageApps.chat, terminal: Bool = false,
         passwordField: Bool = false) {
        self.tells = tells
        learned = LearnedStore(file: file, autocomplete: AutocompleteStore(), temperature: TemperatureSupport(file: nil))
        if on { for _ in 0..<3 { learned.mixedSpacing(.spacedByUser) } }
        rig = AutoLanguageRig(start: .chinese, englishWords: [], learned: learned)
        let engine = FakeEngine()
        engine.dictionary = ["women": ["我们"], "yong": ["用"], "de": ["的"], "bedrock": ["Bedrock"], "use": ["use"]]
        field = rig.field(app: app, terminal: terminal, passwordField: passwordField, engine: engine)
        if tells != .text {
            field.tellsNoText = true
            field.reading = FakeHost.FieldReads(context: { [unowned self] in context }, text: { _ in nil })
        }
    }

    var document: String { field.document }

    private var context: FieldContext {
        var context = field.context
        guard tells != .text else { return context }
        (context.text, context.beforeCaret) = (nil, .unknown)
        if tells == .nothing { context.selectedRange = nil }
        return context
    }

    func press(_ key: KeyEvent) {
        asked.formUnion(field.context(wantedFor: key).read)
        let handled = tells == .text ? field.press(key) : field.press(key, with: context)
        if !handled, key == backspaceKey { field.document = String(field.document.dropLast()) }
    }

    func type(_ text: String) {
        for character in text {
            press(character == " " ? FakeHost.space : KeyEvent(keyCode: 0, characters: String(character)))
        }
    }

    func pick(_ words: String...) {
        for word in words { type(word + " ") }
    }

    func paste(_ text: String) { field.document += text }

    func click() {
        field.send(.pointerDown)
        field.document = ""
    }

    func backspace(_ times: Int) {
        for _ in 0..<times { press(backspaceKey) }
    }

    func boundTheRun() {
        if tells != .text { type(" ") }
    }

    func said(_ texts: [String]) -> Int {
        field.outputs.filter { if case let .notice(text) = $0 { texts.contains(text) } else { false } }.count
    }

    func spacedByUser() {
        boundTheRun()
        pick("women", "yong")
        type(" ")
        pick("bedrock")
        click()
    }
}

private let linksAndCode = [
    " https://example.com/文档", "\nhttps://example.com/文档", "\nlet x = foo(中", " ~/notes/中", " /usr/local/中",
    " example.com/中", " @小明",
]

@Suite("On screen 0.7.9 A: the text the field really holds")
struct OnScreen079RealTextAcceptanceTests {
    @Test(arguments: linksAndCode)
    func noSpaceAfterAPastedLinkOrCode(_ pasted: String) {
        #expect(!MixedSpacing.isEdge(before: "我们" + pasted, afterEnglishPick: false, picked: "Bedrock"), "the rule itself")
        let page = Page()
        page.pick("women")
        page.paste(pasted)
        page.pick("bedrock")
        #expect(page.document == "我们" + pasted + "Bedrock")
    }

    @Test(arguments: linksAndCode)
    func aWordTypedAfterThePasteIsNotTheWholeText(_ pasted: String) {
        let page = Page()
        page.paste(pasted)
        page.pick("de", "bedrock")
        #expect(page.document == pasted + "的Bedrock")
    }

    @Test(arguments: [" https://example.com/docs", "\nlet x = foo(y"])
    func noSpaceBeforeChineseAfterAPasteThatFollowsAnEnglishPick(_ pasted: String) {
        let page = Page()
        page.pick("bedrock")
        page.paste(pasted)
        page.pick("de")
        #expect(page.document == "Bedrock" + pasted + "的")
    }

    @Test func theFieldIsAskedForItsTextWhenItGivesOnlyWhatIsWanted() {
        let page = Page()
        page.field.readsWhatIsWanted = true
        page.pick("women")
        page.paste(" https://example.com/文档")
        page.pick("bedrock")
        #expect(page.document == "我们 https://example.com/文档Bedrock")
    }

    @Test func pastedChineseAfterATypedCommaGetsItsSpace() {
        let page = Page()
        page.type("de,")
        page.paste("我们")
        page.pick("bedrock")
        #expect(page.document == "的，我们 Bedrock")
    }

    @Test func textTakenAwayBehindItsBackIsGone() {
        let page = Page()
        page.pick("women")
        page.field.document = ""
        page.pick("bedrock")
        #expect(page.document == "Bedrock")
    }

    @Test func aLongPasteIsReadAndOnlyTheScannedLengthIsKept() {
        let page = Page()
        page.pick("women")
        page.paste(String(repeating: "好", count: 1_000))
        page.pick("bedrock")
        #expect(page.document.hasSuffix("好 Bedrock"))
        #expect((page.field.session.knownBefore?.count ?? 0) <= AutoLanguage.scanned)
    }

    @Test func nothingOfTheFieldReachesTheStore() throws {
        let page = Page(on: false)
        page.paste("zebra秘密 ")
        page.spacedByUser()
        #expect(page.learned.flush())
        let text = try String(contentsOf: page.file, encoding: .utf8)
        #expect(!text.contains("zebra") && !text.contains("秘密"), "\(text)")
    }

    @Test func aSpaceTypedAfterAPastedLinkDoesNotCountForTheHabit() {
        let page = Page(on: false)
        for _ in 1...4 {
            page.pick("women")
            page.paste(" https://example.com/文档")
            page.type(" ")
            page.pick("bedrock")
            page.click()
        }
        #expect(!page.learned.spacesMixedText && page.said(started) == 0)
    }

    @Test func aWordAfterAPastedLinkDoesNotCountAgainstTheHabit() {
        let page = Page(on: false)
        page.spacedByUser()
        page.spacedByUser()
        page.pick("women")
        page.paste(" https://example.com/文档")
        page.pick("bedrock")
        page.click()
        page.spacedByUser()
        #expect(page.learned.spacesMixedText)
    }

    @Test func aPasteWhereOurSpaceWasRemovedIsNoRefusal() {
        let page = Page()
        for _ in 1...2 {
            page.pick("bedrock", "de")
            page.backspace(2)
            page.paste(" https://example.com/")
            page.pick("de")
            page.click()
        }
        #expect(page.learned.spacesMixedText && page.said(stopped) == 0)
    }
}

@Suite("On screen 0.7.9 A: a field that tells only its caret")
struct OnScreen079CaretOnlyAcceptanceTests {
    @Test(arguments: [" https://example.com/文档", "\nlet x = foo(中", "好"])
    func afterAPasteNothingIsKnown(_ pasted: String) {
        let page = Page(.caret)
        page.boundTheRun()
        page.pick("women")
        page.paste(pasted)
        page.pick("bedrock")
        #expect(page.document == " 我们" + pasted + "Bedrock")
    }

    @Test func nothingIsCountedForTheHabitAfterAPaste() {
        let page = Page(.caret, on: false)
        for _ in 1...4 {
            page.boundTheRun()
            page.pick("women")
            page.paste(" https://example.com/文档")
            page.type(" ")
            page.pick("bedrock")
            page.click()
        }
        #expect(!page.learned.spacesMixedText && page.said(started) == 0)
    }

    @Test func nothingIsCountedAgainstTheHabitAfterAPaste() {
        let page = Page(.caret, on: false)
        page.spacedByUser()
        page.spacedByUser()
        page.boundTheRun()
        page.pick("women")
        page.paste("好")
        page.pick("bedrock")
        page.click()
        page.spacedByUser()
        #expect(page.learned.spacesMixedText)
    }
}

@Suite("On screen 0.7.9 A: a field that tells neither")
struct OnScreen079ToldNothingAcceptanceTests {
    @Test func aFragmentAfterAnUnknownStartGetsNoSpace() {
        let page = Page(.nothing)
        page.click()
        page.pick("women", "bedrock", "de")
        #expect(page.document == "我们Bedrock的")
    }

    @Test func aRunThatReachesATypedSpaceIsKnown() {
        let page = Page(.nothing)
        page.click()
        page.type(" ")
        page.pick("women", "bedrock", "de")
        #expect(page.document == " 我们 Bedrock 的")
    }

    @Test func textFromAKnownStartIsAsToday() {
        let page = Page(.nothing)
        page.rig.answer(page.field, title: "x", before: "")
        page.pick("women", "yong", "bedrock", "de")
        #expect(page.document == "我们用 Bedrock 的")
    }
}

@Suite("On screen 0.7.9 A: plain typing stays")
struct OnScreen079PlainTypingAcceptanceTests {
    @Test(arguments: OnScreen079Tells.allCases)
    func startedAfterThree(_ tells: OnScreen079Tells) {
        let page = Page(tells, on: false)
        for round in 1...3 {
            page.spacedByUser()
            #expect(page.said(started) == (round == 3 ? 1 : 0), "round \(round)")
        }
        #expect(page.learned.spacesMixedText)
    }

    @Test(arguments: OnScreen079Tells.allCases)
    func theSpaceInOrdinaryText(_ tells: OnScreen079Tells) {
        let page = Page(tells)
        page.boundTheRun()
        page.pick("women", "yong", "bedrock", "de")
        #expect(page.document.trimmingCharacters(in: .whitespaces) == "我们用 Bedrock 的")
    }

    @Test(arguments: OnScreen079Tells.allCases)
    func stoppedAfterTwoRefusals(_ tells: OnScreen079Tells) {
        let page = Page(tells)
        for round in 1...2 {
            page.boundTheRun()
            page.pick("bedrock", "de")
            #expect(page.document.hasSuffix("Bedrock 的"), "round \(round): \(page.document)")
            page.backspace(2)
            page.pick("de")
            #expect(page.document.hasSuffix("Bedrock的"), "round \(round): \(page.document)")
            #expect(page.said(stopped) == (round == 2 ? 1 : 0), "round \(round)")
            page.click()
        }
        #expect(!page.learned.spacesMixedText)
    }
}

@Suite("On screen 0.7.9 A: who pays for the read")
struct OnScreen079ReadGateAcceptanceTests {
    @Test func noTextIsReadWithoutTheHabitUnderWay() {
        let page = Page(on: false)
        page.pick("women", "yong", "bedrock", "de")
        #expect(!page.asked.contains(.text) && page.field.fieldReads == 0)
    }

    struct Place: Sendable, CustomTestStringConvertible {
        var testDescription: String
        var app = AutoLanguageApps.chat
        var terminal = false
        var password = false
    }

    static let places = [
        Place(testDescription: "password field", password: true),
        Place(testDescription: "terminal", app: AutoLanguageApps.terminal, terminal: true),
        Place(testDescription: "Xcode", app: "com.apple.dt.Xcode"),
        Place(testDescription: "VS Code", app: "com.microsoft.VSCode"),
        Place(testDescription: "remote desktop", app: "com.microsoft.rdc.macos"),
    ]

    @Test(arguments: places)
    func noTextIsReadThere(_ place: Place) {
        let page = Page(app: place.app, terminal: place.terminal, passwordField: place.password)
        page.pick("women", "bedrock", "de")
        #expect(!page.asked.contains(.text) && page.field.fieldReads == 0)
    }
}

import Foundation
import Testing
@testable import AllInOneIMECore
import AllInOneIMETestSupport

private typealias Apps = AutoLanguageApps
private typealias Messages = AutoLanguageMessages
private typealias LanguageRig = AutoLanguageRig

private extension FakeHost {
    var language: Language { composer.inputLanguage }
    var candidateRows: [String] { panel?.rows.map(\.text) ?? [] }
}

struct AutoLanguageScriptCase: Sendable, CustomTestStringConvertible {
    var text: String
    var language: Language?
    var testDescription: String { text }
}

@Suite("Auto language (A1–A9)")
struct AutoLanguageAcceptanceTests {

    @Test func theTextAlreadyBeforeTheCaretChoosesTheLanguageFirst() {
        let rig = LanguageRig(start: .english)
        let earlier = rig.field()
        rig.answer(earlier, title: "Design review - Acme", specific: true)
        earlier.type("ok")
        let field = rig.field()
        #expect(rig.answer(field, title: "Design review - Acme", before: "明天下午三点开会，", messages: Messages.english,
                           specific: true), "no read of the conversation was asked")
        #expect(field.language == .chinese, "the Chinese draft before the caret comes first")
        let empty = rig.field()
        #expect(rig.answer(empty, title: "Design review - Acme", before: "", messages: Messages.chinese, specific: true))
        #expect(empty.language == .english, "the conversation was last typed in English")
    }

    @Test func theLanguageLastTypedInTheConversationComesBeforeItsMessages() {
        let rig = LanguageRig(start: .english)
        let earlier = rig.field()
        rig.answer(earlier, title: "Design review - Acme", specific: true)
        rig.shiftTap(earlier)
        earlier.type("nihao ")
        #expect(earlier.document == "你好", "\(earlier.document)")
        let field = rig.field()
        #expect(rig.answer(field, title: "Design review - Acme", messages: Messages.english, specific: true))
        #expect(field.language == .chinese, "the conversation was last typed in Chinese")
    }

    @Test(arguments: [Language.english, .chinese])
    func theConversationsLastMessagesChooseWhenNothingElseDoes(_ start: Language) {
        let rig = LanguageRig(start: start)
        let field = rig.field()
        let messages = start == .english ? Messages.chinese : Messages.english
        #expect(rig.answer(field, title: "Weekend plans", messages: messages))
        #expect(field.language == (start == .english ? .chinese : .english))
    }

    @Test func withNothingToGoByAFieldStartsInItsAppsStartingInputAsBefore() {
        let rig = LanguageRig(start: .chinese)
        rig.world.config.changeProfile(for: Apps.mail) { $0.startingInput = .language(.english) }
        let mail = rig.field(app: Apps.mail)
        #expect(rig.answer(mail, title: "Inbox", messages: nil))
        #expect(mail.language == .english, "the app's own starting input")
        let chat = rig.field()
        #expect(rig.answer(chat, title: "Lunch", messages: nil))
        #expect(chat.language == .chinese, "the default input")
    }

    static let dominant = [
        AutoLanguageScriptCase(text: "我们下周一再讨论这个 PR 吧", language: .chinese),
        AutoLanguageScriptCase(text: "明天的会改到下午三点", language: .chinese),
        AutoLanguageScriptCase(text: "Can you review the patch before lunch? 谢谢", language: .english),
        AutoLanguageScriptCase(text: "Sounds good, see you there", language: .english),
    ]

    @Test(arguments: dominant)
    func aTextIsInTheLanguageOfItsDominantScript(_ c: AutoLanguageScriptCase) throws {
        let expected = try #require(c.language)
        let rig = LanguageRig(start: expected == .chinese ? .english : .chinese)
        let field = rig.field()
        #expect(rig.answer(field, title: "Notes", before: c.text))
        #expect(field.language == expected)
    }

    static let noAnswer = [
        AutoLanguageScriptCase(text: "x", language: nil),
        AutoLanguageScriptCase(text: "早上 good morning", language: nil),
        AutoLanguageScriptCase(text: "if (count > 0) { return items[0]; }", language: nil),
        AutoLanguageScriptCase(text: "https://github.com/example/project/pull/42 www.example.com/docs", language: nil),
        AutoLanguageScriptCase(text: "~/Documents/notes/todo.md /usr/local/bin/swift", language: nil),
    ]

    @Test(arguments: noAnswer)
    func tooLittleTextATieCodeWebAddressesAndPathsGiveNoAnswer(_ c: AutoLanguageScriptCase) {
        for start in [Language.chinese, .english] {
            let rig = LanguageRig(start: start)
            let field = rig.field()
            #expect(rig.answer(field, title: "Notes", before: c.text, messages: c.text))
            #expect(field.language == start, "started in \(start)")
        }
    }

    @Test func shortEnglishMessagesUnderChineseInterfaceTimestampsAreEnglish() {
        let rig = LanguageRig(start: .chinese)
        let field = rig.field()
        let messages = "今天\n下午 2:23\nok\n下午 2:24\nsounds good\n下午 2:25\nsee you"
        #expect(rig.answer(field, title: "Weekend plans", messages: messages))
        #expect(field.language == .english)
    }

    @Test func chineseMessagesUnderEnglishSenderNamesAreChinese() {
        let rig = LanguageRig(start: .english)
        let field = rig.field()
        let messages = "Yesterday\nAlice Smith\n好的\n10:02 AM\nWang Fang\n收到\n10:05 AM\nAlice Smith\n嗯\nWang Fang\n明天见"
        #expect(rig.answer(field, title: "Project chat", messages: messages))
        #expect(field.language == .chinese)
    }
}

extension AutoLanguageAcceptanceTests {
    private func switchedInChat(_ rig: LanguageRig, name: String, messages: String, to language: Language) {
        let field = rig.field(app: Apps.messenger)
        rig.answer(field, title: "Messenger", name: name, messages: messages)
        if field.language != language { rig.shiftTap(field) }
        #expect(field.language == language, "\(name)")
    }

    @Test func twoChatsWithTheSameWindowTitleAndDifferentNamesRememberDifferentLanguages() {
        let rig = LanguageRig(start: .chinese)
        switchedInChat(rig, name: "王芳", messages: Messages.english, to: .chinese)
        switchedInChat(rig, name: "Tom", messages: Messages.chinese, to: .english)
        let wang = rig.field(app: Apps.messenger)
        #expect(rig.answer(wang, title: "Messenger", name: "王芳", messages: Messages.english))
        #expect(wang.language == .chinese, "王芳's chat was last typed in Chinese")
        let tom = rig.field(app: Apps.messenger)
        #expect(rig.answer(tom, title: "Messenger", name: "Tom", messages: Messages.chinese))
        #expect(tom.language == .english, "Tom's chat was last typed in English")
    }

    @Test func anotherAppOrAnotherWindowTitleIsAnotherConversation() {
        let rig = LanguageRig(start: .english)
        let general = rig.field()
        rig.answer(general, title: "#general - Acme", specific: true)
        rig.shiftTap(general)
        let random = rig.field()
        #expect(rig.answer(random, title: "#random - Acme", specific: true))
        #expect(random.language == .english, "another window title")
        let elsewhere = rig.field(app: Apps.messenger)
        #expect(rig.answer(elsewhere, title: "#general - Acme", specific: true))
        #expect(elsewhere.language == .english, "the same title in another app")
        let again = rig.field()
        #expect(rig.answer(again, title: "#general - Acme", specific: true))
        #expect(again.language == .chinese)
    }

    @Test func aReadThatComesAfterTheUserTypedChangesNothing() {
        let rig = LanguageRig(start: .english)
        let field = rig.field()
        field.type("hi")
        #expect(rig.answer(field, title: "Weekend plans", messages: Messages.chinese))
        #expect(field.language == .english, "the user typed before the answer came")
    }

    @Test func afterTheUsersOwnShiftNothingAutomaticChangesItInThatConversation() {
        let rig = LanguageRig(start: .english)
        let field = rig.field()
        #expect(rig.answer(field, title: "设计评审 - Acme", messages: Messages.chinese, specific: true))
        #expect(field.language == .chinese, "chosen from the messages")
        rig.shiftTap(field)
        #expect(field.language == .english, "the user's own switch")
        field.send(.pointerDown)
        rig.passTime(field)
        rig.answer(field, title: "设计评审 - Acme", messages: Messages.chinese, specific: true)
        #expect(field.language == .english)
        field.type("ok")
        field.press(FakeHost.enter)
        rig.passTime(field)
        rig.answer(field, title: "设计评审 - Acme", messages: Messages.chinese, specific: true)
        #expect(field.language == .english)
        let next = rig.field()
        #expect(rig.answer(next, title: "设计评审 - Acme", messages: Messages.chinese, specific: true))
        #expect(next.language == .english, "the conversation is remembered by the user's switch")
    }

    enum ChannelChange: String, CaseIterable, Sendable {
        case click, keyTheAppTakes
    }

    @Test(arguments: ChannelChange.allCases)
    func anotherChannelInTheSameEmptyFieldChoosesTheLanguageAgain(_ change: ChannelChange) {
        let rig = LanguageRig(start: .chinese)
        let field = rig.field()
        #expect(rig.answer(field, title: "#launch - Acme", messages: Messages.english))
        #expect(field.language == .english)
        switch change {
        case .click: field.send(.pointerDown)
        case .keyTheAppTakes: field.press(KeyEvent(keyCode: VirtualKey.down, characters: "\u{F701}", modifiers: .option))
        }
        rig.passTime(field)
        #expect(field.conversationReads.count >= 2, "the conversation wasn't read again")
        rig.answer(field, title: "#产品讨论 - Acme", messages: Messages.chinese)
        #expect(field.language == .chinese, "chosen again for the new channel")
    }
}

extension AutoLanguageAcceptanceTests {
    enum NeverHere: String, CaseIterable, Sendable {
        case passwordField, secureInput, terminal, oneInputLanguage
    }

    @Test(arguments: NeverHere.allCases)
    func theLanguageIsNeverChosenAutomatically(_ place: NeverHere) {
        let rig = LanguageRig(start: .english, languages: place == .oneInputLanguage ? [.english] : [.chinese, .english])
        rig.world.secureInput = place == .secureInput
        let field = place == .terminal ? rig.field(app: Apps.terminal, terminal: true)
            : rig.field(passwordField: place == .passwordField)
        rig.answer(field, title: "设计评审", before: "我们明天再讨论这个问题", messages: Messages.chinese)
        #expect(field.language == .english)
    }

    @Test func weChatStartsInChineseWhateverTheDefaultInput() {
        let rig = LanguageRig(start: .english)
        let field = rig.field(app: Apps.weChat, passwordField: nil)
        #expect(field.language == .chinese)
        #expect(rig.field(app: Apps.chat).language == .english, "another app starts in the default input")
    }

    @Test func weChatsOwnStartingInputInSettingsComesFirst() {
        let rig = LanguageRig(start: .chinese)
        rig.world.config.changeProfile(for: Apps.weChat) { $0.startingInput = .language(.english) }
        #expect(rig.field(app: Apps.weChat, passwordField: nil).language == .english)
    }

    @Test func aStartingInputLearnedInWeChatComesFirst() {
        let rig = LanguageRig(start: .english)
        for _ in 0..<2 {
            let field = rig.field(app: Apps.weChat, passwordField: nil)
            rig.shiftTap(field)
            field.type("ok")
        }
        #expect(rig.field(app: Apps.weChat, passwordField: nil).language == .english)
    }

    @Test func switchingToEnglishOnceInWeChatDoesNotCarryToTheNextField() {
        let rig = LanguageRig(start: .english)
        let field = rig.field(app: Apps.weChat, passwordField: nil)
        rig.answer(field, title: "WeChat")
        rig.shiftTap(field)
        field.type("ok thanks")
        #expect(field.language == .english)
        let next = rig.field(app: Apps.weChat, passwordField: nil)
        rig.answer(next, title: "WeChat")
        #expect(next.language == .chinese, "nothing remembered per conversation in WeChat")
    }
}

extension AutoLanguageAcceptanceTests {
    static let englishWords = ["hello", "github", "kubectl", "can", "he", "long", "hen", "bug", "thanks", "ok"]

    static func pinyinEngine() -> FakeEngine {
        let engine = FakeEngine()
        engine.dictionary["hello"] = ["和了咯", "hello"]
        engine.dictionary["github"] = ["个体", "github"]
        engine.dictionary["kubectl"] = ["酷不", "kubectl"]
        engine.dictionary["can"] = ["参", "残", "惨"]
        engine.dictionary["he"] = ["和", "合", "河"]
        engine.dictionary["long"] = ["龙", "隆", "笼"]
        engine.dictionary["hen"] = ["很", "恨", "狠"]
        return engine
    }

    @Test(arguments: ["hello", "github", "kubectl"])
    func lettersThatAreAnEnglishWordAndNoPinyinOfferTheWordFirst(_ word: String) {
        let rig = LanguageRig(start: .chinese, englishWords: Self.englishWords)
        let field = rig.field(engine: Self.pinyinEngine())
        rig.answer(field, title: "Notes")
        field.type(word)
        #expect(field.candidateRows.first == word, "\(field.candidateRows)")
        field.press(FakeHost.space)
        #expect(field.document == word)
    }

    @Test(arguments: ["can", "he", "long"])
    func pinyinLettersWithNothingEnglishBeforeStayChineseFirst(_ word: String) {
        let rig = LanguageRig(start: .chinese, englishWords: Self.englishWords)
        let field = rig.field(engine: Self.pinyinEngine())
        rig.answer(field, title: "Notes")
        field.type(word)
        #expect(field.candidateRows.first?.allSatisfy(\.isASCII) == false, "\(field.candidateRows)")
    }

    @Test(arguments: ["can", "he", "long"])
    func afterAnEnglishWordTypedAndASpaceLettersThatArePinyinTooOfferTheEnglishWordFirst(_ word: String) {
        let rig = LanguageRig(start: .english, englishWords: Self.englishWords)
        let field = rig.field(engine: Self.pinyinEngine())
        rig.answer(field, title: "Notes")
        field.type("thanks ")
        rig.shiftTap(field)
        #expect(field.language == .chinese)
        field.type(word)
        #expect(field.candidateRows.first == word, "\(field.candidateRows)")
        field.press(FakeHost.space)
        #expect(field.document == "thanks " + word)
    }

    @Test(arguments: ["can", "he", "long"])
    func afterAnEnglishWordAndASpaceAlreadyInTheFieldThePinyinLettersOfferTheEnglishWordFirst(_ word: String) {
        let rig = LanguageRig(start: .chinese, englishWords: Self.englishWords)
        let field = rig.field(engine: Self.pinyinEngine())
        #expect(rig.answer(field, title: "Notes", before: "I "))
        #expect(field.language == .chinese)
        field.type(word)
        #expect(field.candidateRows.first == word, "\(field.candidateRows)")
    }

    static let hanRightBefore = [
        ("这个 bug ", "hen"), ("我们这周都用 GitHub ", "can"), ("我们这周都用 GitHub ", "he"), ("明天 review ", "long"),
    ]

    @Test(arguments: hanRightBefore)
    func withAHanCharacterRightBeforeThePinyinLettersStayChineseFirst(_ before: String, _ letters: String) {
        let rig = LanguageRig(start: .chinese, englishWords: Self.englishWords)
        let field = rig.field(engine: Self.pinyinEngine())
        #expect(rig.answer(field, title: "Notes", before: before))
        #expect(field.language == .chinese)
        field.type(letters)
        #expect(field.candidateRows.first?.allSatisfy(\.isASCII) == false, "\(field.candidateRows)")
        if letters == "hen" { #expect(field.candidateRows.first == "很", "\(field.candidateRows)") }
    }

    @Test func afterChineseAndAnEnglishWordTypedHereThePinyinLettersStayChineseFirst() {
        let rig = LanguageRig(start: .chinese, englishWords: Self.englishWords)
        let field = rig.field(engine: Self.pinyinEngine())
        rig.answer(field, title: "Notes")
        field.type("nihao ")
        rig.shiftTap(field)
        field.type("bug ")
        rig.shiftTap(field)
        #expect(field.document == "你好bug " && field.language == .chinese, "\(field.document)")
        field.type("hen")
        #expect(field.candidateRows.first == "很", "\(field.candidateRows)")
    }

    @Test(arguments: ["can", "he", "long"])
    func hanCharactersFarBeforeTheCaretDoNotKeepTheEnglishWordFromComingFirst(_ word: String) {
        let far = "我们下周一上午十点在三楼的大会议室开这个季度的产品评审会，请大家提前准备好材料。"
        let since = "Please check the release notes and the migration guide before Friday, I "
        #expect(since.count >= 60)
        let rig = LanguageRig(start: .chinese, englishWords: Self.englishWords)
        let field = rig.field(engine: Self.pinyinEngine())
        #expect(rig.answer(field, title: "Notes", before: far + since))
        #expect(field.language == .chinese)
        field.type(word)
        #expect(field.candidateRows.first == word, "\(field.candidateRows)")
    }
}

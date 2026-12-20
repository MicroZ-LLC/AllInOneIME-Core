import Foundation
import Testing
@testable import AllInOneIMECore
import AllInOneIMETestSupport

private typealias Apps = AutoLanguageApps
private typealias Messages = AutoLanguageMessages
private typealias LanguageRig = AutoLanguageRig

private extension FakeHost {
    var language: Language { composer.inputLanguage }
}

private enum Keys {
    static let backspace = KeyEvent(keyCode: VirtualKey.delete, characters: "\u{7F}")
    static let left = KeyEvent(keyCode: VirtualKey.left, characters: "\u{F702}")
    static let optionDown = KeyEvent(keyCode: VirtualKey.down, characters: "\u{F701}", modifiers: .option)
    static let commandK = KeyEvent(keyCode: 0x28, characters: "k", charactersIgnoringModifiers: "k", modifiers: .command)
}

@Suite("Auto language: conversations (the owner's decisions of 2026-12-01, D4–D8)")
struct AutoLanguageConversationsAcceptanceTests {
    private func typed(_ rig: LanguageRig, in language: Language, app: String = Apps.chat, title: String,
                       name: String? = nil, specific: Bool = false, toolbar: Bool = false) {
        let field = rig.field(app: app)
        rig.answer(field, title: title, name: name, specific: specific, toolbar: toolbar)
        if field.language != language { rig.shiftTap(field) }
        field.type(language == .chinese ? "nihao " : "ok ")
        #expect(field.language == language, "\(title)")
    }

    @Test func aNativeAppsFixedWindowTitleWithNoChatNameRemembersNothing() {
        let rig = LanguageRig(start: .english)
        typed(rig, in: .chinese, app: Apps.messenger, title: "Messenger")
        let next = rig.field(app: Apps.messenger)
        #expect(rig.answer(next, title: "Messenger", messages: Messages.english))
        #expect(next.language == .english, "nothing remembered by a title that may be every chat's")
        let chinese = rig.field(app: Apps.messenger)
        #expect(rig.answer(chinese, title: "Messenger", messages: Messages.chinese))
        #expect(chinese.language == .chinese, "the messages above the field")
        let none = rig.field(app: Apps.messenger)
        #expect(rig.answer(none, title: "Messenger", messages: nil))
        #expect(none.language == .english, "the app's starting input")
    }

    @Test func whatWasRememberedIsNotRecalledByATitleThatDoesNotTellTheConversation() {
        let rig = LanguageRig(start: .english)
        typed(rig, in: .chinese, title: "Chat", specific: true)
        let native = rig.field()
        #expect(rig.answer(native, title: "Chat", messages: nil))
        #expect(native.language == .english, "nothing recalled")
        let page = rig.field()
        #expect(rig.answer(page, title: "Chat", messages: nil, specific: true))
        #expect(page.language == .chinese, "the page's conversation is still remembered")
    }

    @Test func aWebPagesTitleOrAChatNameFoundRemembersTheConversation() {
        let rig = LanguageRig(start: .english)
        typed(rig, in: .chinese, title: "Design review - Acme", specific: true)
        typed(rig, in: .chinese, app: Apps.messenger, title: "Messenger", name: "王芳")
        let page = rig.field()
        #expect(rig.answer(page, title: "Design review - Acme", messages: Messages.english, specific: true))
        #expect(page.language == .chinese, "inside a web page")
        let chat = rig.field(app: Apps.messenger)
        #expect(rig.answer(chat, title: "Messenger", name: "王芳", messages: Messages.english))
        #expect(chat.language == .chinese, "the chat's name was found")
        let other = rig.field(app: Apps.messenger)
        #expect(rig.answer(other, title: "Messenger", name: "Tom", messages: Messages.english))
        #expect(other.language == .english, "another chat of the same window title")
    }

    @Test(arguments: ["(3) Design review - Acme", "[2] Design review - Acme", "(99+) Design review - Acme"])
    func aTitlesUnreadCounterDoesNotMakeAnotherConversation(_ counted: String) {
        let rig = LanguageRig(start: .english)
        typed(rig, in: .chinese, title: "Design review - Acme", specific: true)
        let field = rig.field()
        #expect(rig.answer(field, title: counted, messages: Messages.english, specific: true))
        #expect(field.language == .chinese, "the conversation remembered without the counter")
        let other = LanguageRig(start: .english)
        typed(other, in: .chinese, title: counted, specific: true)
        let plain = other.field()
        #expect(other.answer(plain, title: "Design review - Acme", messages: Messages.english, specific: true))
        #expect(plain.language == .chinese)
    }

    @Test func aCounterComingUpInTheSameFieldIsTheSameConversation() {
        let rig = LanguageRig(start: .english)
        let field = rig.field()
        #expect(rig.answer(field, title: "WhatsApp", name: "Tom", messages: Messages.chinese))
        #expect(field.language == .chinese)
        rig.shiftTap(field)
        #expect(rig.after(field, click: true) == 2, "a click has the conversation read again")
        rig.answer(field, title: "(3) WhatsApp", name: "Tom", messages: Messages.chinese)
        #expect(field.language == .english, "the same conversation: the user's switch stands")
    }

    @Test(arguments: [["Inbox (3) - someone - Gmail", "Inbox (4) - someone - Gmail"],
                      ["Inbox (4) - someone - Gmail", "Inbox (3) - someone - Gmail"],
                      ["Inbox (9) - someone - Gmail", "Inbox (10) - someone - Gmail"]])
    func anUnreadCounterInTheMiddleOfATitleDoesNotMakeAnotherConversation(_ titles: [String]) {
        let rig = LanguageRig(start: .english)
        typed(rig, in: .chinese, app: Apps.mail, title: titles[0], specific: true)
        let field = rig.field(app: Apps.mail)
        #expect(rig.answer(field, title: titles[1], messages: Messages.english, specific: true))
        #expect(field.language == .chinese, "the conversation remembered whatever the counter says")
        rig.shiftTap(field)
        #expect(field.language == .english)
        #expect(rig.after(field, click: true) == 2, "a click has the conversation read again")
        rig.answer(field, title: titles[0], messages: Messages.chinese, specific: true)
        #expect(field.language == .english, "the same conversation: the user's switch stands")
    }

    @Test(arguments: [["Tom", nil], [nil, "Tom"]] as [[String?]])
    func theChatNameFoundOrMissedBetweenTwoReadsOfOneTitleIsTheSameConversation(_ names: [String?]) {
        let rig = LanguageRig(start: .english)
        let field = rig.field(app: Apps.messenger)
        #expect(rig.answer(field, title: "Messenger", name: names[0], messages: Messages.chinese))
        #expect(field.language == .chinese)
        rig.shiftTap(field)
        #expect(field.language == .english)
        #expect(rig.after(field, click: true) == 2, "a click has the conversation read again")
        rig.answer(field, title: "Messenger", name: names[1], messages: Messages.chinese)
        #expect(field.language == .english, "not another conversation: nothing is chosen again")
        field.type("ok ")
        let next = rig.field(app: Apps.messenger)
        #expect(rig.answer(next, title: "Messenger", name: "Tom", messages: Messages.chinese))
        #expect(next.language == .english, "Tom's chat was last typed in English")
    }

    @Test func aFieldInAToolbarAppliesNothingFromMemoryOrMessages() {
        let rig = LanguageRig(start: .english)
        typed(rig, in: .chinese, title: "设计评审 - Acme", specific: true)
        let bar = rig.field()
        rig.answer(bar, title: "设计评审 - Acme", messages: Messages.chinese, specific: true, toolbar: true)
        #expect(bar.language == .english, "neither the page's remembered language nor its messages")
        let page = rig.field()
        #expect(rig.answer(page, title: "设计评审 - Acme", messages: nil, specific: true))
        #expect(page.language == .chinese, "the page's own field still recalls it")
    }

    @Test func whatIsTypedInAToolbarsFieldIsNotRemembered() {
        let rig = LanguageRig(start: .english)
        typed(rig, in: .chinese, title: "Design review - Acme", specific: true, toolbar: true)
        let page = rig.field()
        #expect(rig.answer(page, title: "Design review - Acme", messages: nil, specific: true))
        #expect(page.language == .english, "nothing remembered from the address bar")
        typed(rig, in: .chinese, title: "Design review - Acme", specific: true)
        typed(rig, in: .english, title: "Design review - Acme", specific: true, toolbar: true)
        let again = rig.field()
        #expect(rig.answer(again, title: "Design review - Acme", messages: nil, specific: true))
        #expect(again.language == .chinese)
    }

    enum Late: String, CaseIterable, Sendable {
        case fieldEmptyNothingTyped, typedSinceTheReadWasAsked, textAlreadyInTheField
    }

    @Test(arguments: Late.allCases)
    func aLateAnswerForAnotherConversationIsAppliedOnlyInAnEmptyFieldWithNothingTypedSince(_ late: Late) {
        let rig = LanguageRig(start: .chinese)
        let field = rig.field()
        #expect(rig.answer(field, title: "#launch - Acme", messages: Messages.english, specific: true))
        #expect(field.language == .english)
        if late == .textAlreadyInTheField { field.type("see you") }
        #expect(rig.after(field, click: true) == 2, "the conversation wasn't read again")
        if late == .typedSinceTheReadWasAsked { field.type("ok") }
        let before = [Late.fieldEmptyNothingTyped: "", .typedSinceTheReadWasAsked: "ok", .textAlreadyInTheField: "see you"]
        rig.answer(field, title: "#产品讨论 - Acme", before: before[late], messages: Messages.chinese, specific: true)
        #expect(field.language == (late == .fieldEmptyNothingTyped ? .chinese : .english), "\(late)")
    }

    struct OwnSwitch: Sendable, CustomTestStringConvertible {
        var click: Bool
        var typedBeforeTheAnswer: Bool
        var testDescription: String {
            (click ? "a click on another channel" : "⌘K, a shortcut the app took")
                + (typedBeforeTheAnswer ? ", typed before the answer" : ", the answer before anything is typed")
        }

        static let all = [true, false].flatMap { click in
            [false, true].map { OwnSwitch(click: click, typedBeforeTheAnswer: $0) }
        }
    }

    @Test(arguments: OwnSwitch.all)
    func theUsersOwnSwitchBeforeTheNewConversationsAnswerStandsAndIsTheNewConversations(_ c: OwnSwitch) {
        let rig = LanguageRig(start: .english)
        typed(rig, in: .chinese, title: "#launch - Acme", specific: true)
        let field = rig.field()
        #expect(rig.answer(field, title: "#launch - Acme", messages: Messages.english, specific: true))
        #expect(field.language == .chinese, "the old conversation's language")
        #expect(rig.after(field, click: c.click, key: c.click ? nil : Keys.commandK) == 2, "the conversation wasn't read again")
        rig.shiftTap(field)
        #expect(field.language == .english, "the user's own switch")
        if c.typedBeforeTheAnswer { field.type("ok ") }
        rig.answer(field, title: "#产品讨论 - Acme", before: c.typedBeforeTheAnswer ? "ok " : "", messages: Messages.chinese,
                   specific: true)
        #expect(field.language == .english, "the late answer switched it back")
        rig.passTime(field)
        #expect(field.language == .english, "something switched it back later")
        if !c.typedBeforeTheAnswer { field.type("ok ") }
        #expect(field.language == .english)
        let new = rig.field()
        #expect(rig.answer(new, title: "#产品讨论 - Acme", messages: Messages.chinese, specific: true))
        #expect(new.language == .english, "the new conversation doesn't have the user's choice")
        let old = rig.field()
        #expect(rig.answer(old, title: "#launch - Acme", messages: Messages.english, specific: true))
        #expect(old.language == .chinese, "the user's choice went to the conversation they left")
    }

    @Test func backspaceAndPlainArrowsDoNotHaveTheConversationReadAgain() {
        let rig = LanguageRig(start: .chinese)
        let field = rig.field()
        #expect(rig.answer(field, title: "#launch - Acme", messages: Messages.english, specific: true))
        field.type("ok")
        for key in [Keys.backspace, Keys.backspace, Keys.left, FakeHost.right, FakeHost.up, FakeHost.down, Keys.backspace] {
            #expect(rig.after(field, key: key) == 1, "read again after \(key)")
        }
    }

    @Test func clicksReturnAndShortcutsTheAppTookStillHaveItReadAgain() {
        let rig = LanguageRig(start: .chinese)
        let field = rig.field()
        #expect(rig.answer(field, title: "#launch - Acme", messages: Messages.english, specific: true))
        #expect(rig.after(field, click: true) == 2, "a click")
        rig.answer(field, title: "#launch - Acme", messages: Messages.english, specific: true)
        #expect(rig.after(field, key: FakeHost.enter) == 3, "Return")
        rig.answer(field, title: "#launch - Acme", messages: Messages.english, specific: true)
        #expect(rig.after(field, key: Keys.commandK) == 4, "⌘K")
        rig.answer(field, title: "#launch - Acme", messages: Messages.english, specific: true)
        #expect(rig.after(field, key: Keys.optionDown) == 5, "⌥↓, an arrow with a modifier: a shortcut")
    }

    @Test func withoutTheInstallsSaltNothingIsRemembered() {
        let rig = LanguageRig(start: .english, salt: nil)
        typed(rig, in: .chinese, title: "Design review - Acme", specific: true)
        typed(rig, in: .chinese, app: Apps.messenger, title: "Messenger", name: "王芳")
        let page = rig.field()
        rig.answer(page, title: "Design review - Acme", messages: nil, specific: true)
        #expect(page.language == .english, "a web page's title")
        let chat = rig.field(app: Apps.messenger)
        rig.answer(chat, title: "Messenger", name: "王芳", messages: nil)
        #expect(chat.language == .english, "a chat's name")
    }

    @Test func conversationsAreKeptWithTheInstallsOwnSalt() {
        let first = LanguageRig(start: .english)
        typed(first, in: .chinese, title: "Design review - Acme", specific: true)
        let other = LanguageRig(start: .english, salt: Data(repeating: 0xA5, count: 32), learned: first.learned)
        let stranger = other.field()
        #expect(other.answer(stranger, title: "Design review - Acme", messages: nil, specific: true))
        #expect(stranger.language == .english, "another salt's keys tell nothing")
        let later = LanguageRig(start: .english, learned: first.learned)
        let field = later.field()
        #expect(later.answer(field, title: "Design review - Acme", messages: nil, specific: true))
        #expect(field.language == .chinese, "the same install, a later launch")
    }

    @Test(arguments: ["com.1password.1password", "com.bitwarden.desktop", "org.keepassxc.keepassxc", "com.apple.Passwords"])
    func nothingIsReadInAPasswordManager(_ app: String) {
        let rig = LanguageRig(start: .english)
        for passwordField in [false, nil] as [Bool?] {
            let field = rig.field(app: app, passwordField: passwordField)
            #expect(field.conversationReads.isEmpty, "\(field.conversationReads)")
            field.send(.pointerDown)
            field.type("ok")
            field.press(FakeHost.enter)
            rig.passTime(field)
            #expect(field.conversationReads.isEmpty, "read after a click or Return: \(field.conversationReads)")
            #expect(field.language == .english)
        }
    }
}

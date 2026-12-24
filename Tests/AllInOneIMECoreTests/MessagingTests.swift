import Foundation
import Testing
@testable import AllInOneIMECore

struct MessagingTests {
    let contacts = [
        Contact(name: "张三", handles: ["+1 (555) 010-0100", "zhangsan@example.com"]),
        Contact(name: "张思远", handles: ["13800001111"]),
        Contact(name: "John Appleseed", otherNames: ["Johnny"], handles: ["john@apple.com"]),
        Contact(name: "李四", otherNames: ["", "Acme"], handles: ["+86 139 0000 2222"]),
    ]

    func handles(_ query: String, recent: [String] = []) -> [String] {
        RecipientSearch.results(query, contacts: contacts, recent: recent).map(\.handle)
    }

    @Test func findsByNamePinyinAndInitials() {
        #expect(Contact.pinyin(of: "张三") == ("zhangsan", "zs"))
        #expect(Contact.pinyin(of: "John") == ("", ""))
        #expect(handles("张") == ["+1 (555) 010-0100", "zhangsan@example.com", "13800001111"])
        #expect(handles("zs") == ["+1 (555) 010-0100", "zhangsan@example.com", "13800001111"])
        #expect(handles("zhangsan") == ["+1 (555) 010-0100", "zhangsan@example.com"])
        #expect(handles("zhangsi") == ["13800001111"])
        #expect(handles("li") == ["+86 139 0000 2222"])
        #expect(handles("app") == ["john@apple.com"])
        #expect(handles("JOHNNY") == ["john@apple.com"])
        #expect(handles("acme") == ["+86 139 0000 2222"])
        #expect(RecipientSearch.results("三", contacts: contacts, recent: []).first == Recipient(name: "张三", handle: "+1 (555) 010-0100"))
        #expect(handles("nobody").isEmpty)
    }

    @Test func findsByDigitsAndEmail() {
        #expect(handles("1555") == ["+1 (555) 010-0100"])
        #expect(handles("0000") == ["13800001111", "+86 139 0000 2222"])
        #expect(handles("example") == ["zhangsan@example.com"])
        #expect(handles("john@") == ["john@apple.com"])
        #expect(RecipientSearch.results("+1 555 999 0000", contacts: contacts, recent: []) == [Recipient(name: "", handle: "+1 555 999 0000")])
        #expect(handles("bob@example.org") == ["bob@example.org"])
        #expect(handles("13800001111") == ["13800001111"])
        #expect(RecipientSearch.typedHandle("1234") == nil && RecipientSearch.typedHandle("a@b") == nil
                && RecipientSearch.typedHandle("zs") == nil)
    }

    @Test func recentRecipientsComeFirst() {
        #expect(handles("zs", recent: ["13800001111"]) == ["13800001111", "+1 (555) 010-0100", "zhangsan@example.com"])
        #expect(RecipientSearch.results("", contacts: contacts, recent: ["13900002222", "+44 20 7946 0000"])
            == [Recipient(name: "李四", handle: "+86 139 0000 2222"), Recipient(name: "", handle: "+44 20 7946 0000")])
        #expect(RecipientSearch.results("", contacts: contacts, recent: []).isEmpty)
        #expect(RecipientSearch.sameHandle("+86 138 0000 1111", "13800001111") && RecipientSearch.sameHandle("A@b.com", "a@B.com"))
        #expect(!RecipientSearch.sameHandle("1111", "21111"))
        let recent = RecipientSearch.remember("+86 13800001111", in: ["a@b.com", "138 0000 1111"] + (1...10).map { "\($0)@x.com" })
        #expect(recent.count == RecipientSearch.recentLimit && recent.prefix(2) == ["+86 13800001111", "a@b.com"])
    }

    @Test func atMostEightRows() {
        let many = (1...20).map { Contact(name: "张\($0)", handles: ["\($0)@x.com"]) }
        #expect(RecipientSearch.results("张", contacts: many, recent: []).count == 8)
    }

    @Test func namesFromTheCard() {
        #expect(Contact.displayName(given: "三", family: "张") == "张三")
        #expect(Contact.displayName(given: "John", family: "Appleseed") == "John Appleseed")
        #expect(Contact.displayName(given: "", family: "", nickname: "", organization: "Acme") == "Acme")
    }

    @Test func sendErrorsKeepOnlyTheNumber() {
        #expect(MessageSendError.from(osascriptError: "execution error: Not authorized to send Apple events to Messages. (-1743)") == .notPermitted)
        #expect(MessageSendError.from(osascriptError: "execution error: Messages got an error: Can’t get participant \"x\". (-1728)")
            == .failed(code: -1728))
        #expect(MessageSendError.from(osascriptError: "") == .failed(code: 0))
    }

    @Test func theTextGoesOnUnchanged() async throws {
        var last: ConversionUpdate?
        for try await update in CommandPipeline.unchanged("你好 Apple 336") { last = update }
        #expect(last?.isFinal == true && last?.result.versions.first?.text == "你好 Apple 336")
    }
}

extension ComposerTests {
    var zhang: Recipient { Recipient(name: "张三", handle: "+1 555 0100") }
    var si: Recipient { Recipient(name: "张思", handle: "zs@example.com") }

    func sends(_ effects: [Composer.Effect]) -> [Composer.Effect] {
        effects.filter { if case .sendMessage = $0 { return true } else { return false } }
    }

    func imessage(key: ActionKey = .enter) -> (Composer, FakeEngine) {
        let (c, e) = composer(key: key)
        _ = c.handleKeyDown(at)
        type("ime", c)
        _ = c.handleKeyDown(tab)
        type("zs", c)
        _ = c.receiveRecipients([zhang, si], for: "zs")
        return (c, e)
    }

    @Test func imessagePicksARecipientThenConfirmsBeforeSending() {
        let (c, e) = composer(key: .enter)
        _ = c.handleKeyDown(at)
        type("ime", c)
        _ = c.handleKeyDown(tab)
        #expect(c.draft == "@imessage " && e.ascii && c.recipientQuery == "")
        type("zs", c)
        #expect(c.recipientQuery == "zs" && c.draft == "@imessage zs" && c.currentRecipients.isEmpty)
        #expect(c.receiveRecipients([zhang], for: "z").isEmpty)
        #expect(c.receiveRecipients([zhang, si], for: "zs") == [.showPanel])
        _ = c.handleKeyDown(downKey)
        #expect(c.recipientHighlight == 1)
        _ = c.handleKeyDown(upKey)
        #expect(c.handleKeyDown(tab).effects == [.updateMarkedText, .showPanel])
        #expect(c.messageRecipient == zhang && c.draft == "@imessage " && !e.ascii && c.recipientQuery == nil)
        #expect(c.markedText == "imessage › 张三 › ")
        type("nihao", c)
        _ = c.handleKeyDown(spaceKey)
        #expect(c.markedText == "imessage › 张三 › 你好")
        let confirm = c.handleKeyDown(enterKey)
        #expect(sends(confirm.effects).isEmpty && commits(confirm).isEmpty && c.phase == .choosing)
        #expect(c.choices == [Composer.Choice(label: "⏎", kind: .send, text: "你好", isComplete: true)] && c.highlighted == 0)
        #expect(c.markedText == "imessage › 张三 › 你好")
        #expect(sends(c.handleKeyDown(spaceKey).effects).isEmpty && sends(c.handleKeyDown(k("1")).effects).isEmpty && c.phase == .choosing)
        _ = c.handleKeyDown(escKey)
        #expect(c.phase == .drafting && c.draft == "@imessage 你好" && c.messageRecipient == zhang)
        _ = c.handleKeyDown(enterKey)
        let sent = c.handleKeyDown(enterKey)
        #expect(sends(sent.effects) == [.sendMessage(zhang, text: "你好", command: .imessage)])
        #expect(commits(sent).isEmpty && sent.effects.contains(.updateMarkedText) && sent.effects.contains(.commandUsed("imessage")))
        #expect(c.draft.isEmpty && c.phase == .idle && c.messageRecipient == nil && c.markedText.isEmpty)
    }

    @Test func imessageRecipientByDigitClickOrReturn() {
        let (d, _) = imessage()
        _ = d.handleKeyDown(k("2"))
        #expect(d.messageRecipient == si && d.draft == "@imessage ")
        let (c, _) = imessage()
        _ = c.choose(index: 1)
        #expect(c.messageRecipient == si)
        let (r, _) = imessage()
        let picked = r.handleKeyDown(enterKey)
        #expect(r.messageRecipient == zhang && sends(picked.effects).isEmpty && r.phase == .drafting)
        _ = r.handleKeyDown(backspaceKey)
        #expect(r.messageRecipient == nil && r.draft == "@imessage " && r.recipientQuery == "")
        let (n, _) = composer(key: .enter)
        _ = n.handleKeyDown(at)
        type("ime", n)
        _ = n.handleKeyDown(tab)
        type("555", n)
        _ = n.receiveRecipients([zhang], for: "555")
        _ = n.handleKeyDown(k("1"))
        #expect(n.messageRecipient == nil && n.recipientQuery == "5551")
    }

    @Test func imessageNumberTypedOverTheRecentOnesKeepsItsDigits() {
        let (c, _) = composer(key: .enter)
        _ = c.handleKeyDown(at)
        type("ime", c)
        _ = c.handleKeyDown(tab)
        _ = c.receiveRecipients([zhang], for: "")
        type("+1", c)
        #expect(c.messageRecipient == nil && c.recipientQuery == "+1", "\(c.messageRecipient?.name ?? "-") \(c.recipientQuery ?? "-")")
        type("5550199", c)
        #expect(c.messageRecipient == nil && c.recipientQuery == "+15550199")
        let (p, _) = composer(key: .enter)
        _ = p.handleKeyDown(at)
        type("ime", p)
        _ = p.handleKeyDown(tab)
        _ = p.receiveRecipients([zhang], for: "")
        type("(1", p)
        #expect(p.messageRecipient == nil && p.recipientQuery == "(1")
    }

    @Test func imessageNeedsARecipient() {
        let (c, _) = composer(key: .enter)
        _ = c.handleKeyDown(at)
        type("ime", c)
        _ = c.handleKeyDown(tab)
        type("bob", c)
        let response = c.handleKeyDown(enterKey)
        #expect(response.effects.contains(.notice(c.messages.pickRecipient)) && sends(response.effects).isEmpty)
        #expect(c.phase == .drafting && c.draft == "@imessage bob")
        _ = c.handleKeyDown(escKey)
        #expect(c.draft.isEmpty && c.messageRecipient == nil && c.phase == .idle)
    }

    @Test func imessageRunsCommandsInsideTheMessageFirst() {
        let (c, _) = composer(key: .enter)
        let stock = CustomCommand(name: "stock", type: .run, argv: ["stock", "{input}"])
        c.commands = Command.catalog([stock])
        _ = c.handleKeyDown(at)
        type("ime", c)
        _ = c.handleKeyDown(tab)
        type("zs", c)
        _ = c.receiveRecipients([zhang], for: "zs")
        _ = c.handleKeyDown(tab)
        _ = c.handleKeyDown(at)
        type("st", c)
        _ = c.handleKeyDown(tab)
        type("AAPL", c)
        #expect(c.draft == "@imessage @stock AAPL" && c.markedText == "imessage › 张三 › stock › AAPL")
        let run = c.handleKeyDown(enterKey)
        let plan = CommandPlan.make("@stock AAPL", commands: c.commands)
        #expect(run.effects.first == .startPlan(outer: .imessage, plan: plan, id: 1) && sends(run.effects).isEmpty)
        #expect(plan.inner.map(\.argument) == ["AAPL"])
        _ = c.receive(ConversionResult(versions: [CandidateLine("Apple Inc. AAPL 336.64 USD")]), isFinal: true, id: 1)
        #expect(c.phase == .choosing && c.choices.first?.text == "Apple Inc. AAPL 336.64 USD" && c.choices.first?.kind == .send)
        let sent = c.handleKeyDown(enterKey)
        #expect(sends(sent.effects) == [.sendMessage(zhang, text: "Apple Inc. AAPL 336.64 USD", command: .imessage)] && commits(sent).isEmpty)
    }

    @Test func imessagePastedCodeCommandsStayText() {
        let (c, _) = imessage()
        c.commands = Command.catalog([CustomCommand(name: "stock", type: .run, argv: ["stock", "{input}"])], plugins: [calculatorPlugin])
        _ = c.handleKeyDown(tab)
        paste("@py「import os」 @stock AAPL @calculator 2*3", into: c)
        let run = c.handleKeyDown(enterKey)
        guard case let .startPlan(outer, plan, _)? = run.effects.first else {
            Issue.record("expected a plan, got \(run.effects)")
            return
        }
        #expect(outer == .imessage && plan.inner.map(\.command.name) == ["calculator"])
        #expect(run.effects.contains(.notice(c.messages.codeNotRun)) && sends(run.effects).isEmpty)
        let (d, _) = imessage()
        _ = d.handleKeyDown(tab)
        paste("@js 1+1", into: d)
        let shown = d.handleKeyDown(enterKey)
        #expect(d.phase == .choosing && d.choices.first?.text == "@js 1+1" && d.choices.first?.kind == .send)
        #expect(shown.effects.contains(.notice(d.messages.codeNotRun)) && sends(shown.effects).isEmpty)
    }

    @Test func imessageFailedCommandIsNeverInserted() {
        let (c, _) = imessage(key: .optionTap)
        let stock = CustomCommand(name: "stock", type: .run, argv: ["stock", "{input}"])
        c.commands = Command.catalog([stock])
        _ = c.handleKeyDown(tab)
        type("@stock X", c)
        _ = tapOption(c)
        _ = c.fail("@stock: failed", id: 1)
        let retry = c.handleKeyDown(enterKey)
        #expect(commits(retry).isEmpty && sends(retry.effects).isEmpty && retry.effects.contains { if case .startPlan = $0 { return true } else { return false } })
    }

    @Test func imessageIsRefusedDuringSecureInput() {
        let (c, _) = imessage()
        c.secureInputActive = { true }
        _ = c.handleKeyDown(tab)
        type("hi", c)
        _ = c.handleKeyDown(spaceKey)
        let response = c.handleKeyDown(enterKey)
        #expect(response.effects.contains(.notice(c.messages.secureInputCommand)) && c.phase == .drafting && sends(response.effects).isEmpty)
    }
}

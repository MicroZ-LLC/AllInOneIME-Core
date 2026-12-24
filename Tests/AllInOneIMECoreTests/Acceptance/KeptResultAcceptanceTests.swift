import Foundation
import Testing
@testable import AllInOneIMECore
import AllInOneIMETestSupport

struct KeptResultAcceptanceTests {
    func inEnglish(_ body: (KRWorld, KRRig) throws -> Void) async throws {
        try await withInterfaceLanguage("en") {
            let world = KRWorld(language: "en")
            try body(world, KRRig(world))
        }
    }

    func keptAndListed(_ rig: KRRig, _ ticket: FieldTicket = KRRig.element) throws {
        try rig.ask(ticket: ticket)
        rig.leaveAndComeBack()
        rig.openList(ticket)
    }

    func withoutRequestTime(_ detail: String?) throws -> String? {
        var parts = try #require(detail, "the premise: a first result shows its time").components(separatedBy: " · ")
        let time = parts.removeLast()
        try #require(time.range(of: "^[0-9]+\\.[0-9]s$", options: .regularExpression) != nil, "the premise: the time comes last: \(time)")
        return parts.isEmpty ? nil : parts.joined(separator: " · ")
    }

    @Test func theLastResultIsTheSecondRowOfTheList() async throws {
        try await inEnglish { _, rig in
            try rig.ask()
            rig.leaveAndComeBack()
            rig.openList()
            let rows = try #require(rig.host.panel?.rows)
            try #require(rows.count > 2)
            #expect(rows[1].text == "Last @improve · 3 versions", "\(rig.texts)")
            #expect(rows[1].action == "open" && rows[1].icon == IconToken.command(.improve) && rows[1].pickable)
            #expect(rig.host.panel?.highlighted == 0)
            #expect(!KRRig.versions.contains { rows[1].text.contains($0) || rows[1].comment.contains($0) })
            #expect(!rows[1].comment.contains(KRRig.original))
            #expect(rows.filter { $0.text.hasPrefix("Last ") }.count == 1)
        }
    }

    @Test func theRowInChinese() async throws {
        try await withInterfaceLanguage("zh-Hans") {
            let rig = KRRig(KRWorld(language: "zh-Hans"))
            try keptAndListed(rig)
            #expect(rig.texts.dropFirst().first == "刚才的 @improve · 3 个版本", "\(rig.texts)")
            #expect(rig.resultRow?.action == "打开")
        }
    }

    @Test func oneVersionIsSingular() async throws {
        try await inEnglish { _, rig in
            try rig.ask(versions: ["```drafts\nLet us meet at three.\n```"])
            rig.leaveAndComeBack()
            rig.openList()
            #expect(rig.resultRow?.text == "Last @improve · 1 version", "\(rig.texts)")
        }
    }

    @Test func onlyTheLatestRoundIsCounted() async throws {
        try await inEnglish { _, rig in
            try rig.ask()
            rig.answers(["Three works.", "Three it is."])
            rig.host.type("shorter")
            rig.host.press(FakeHost.enter)
            try #require(rig.host.settle { rig.texts.contains("Three it is.") && rig.host.composer.phase == .choosing })
            rig.leaveAndComeBack()
            rig.openList()
            #expect(rig.resultRow?.text == "Last @improve · 2 versions", "\(rig.texts)")
        }
    }

    @Test func theRowAppearsOnlyOnceTheFieldIsToldAndRowOneStaysHighlighted() async throws {
        try await inEnglish { _, rig in
            try rig.ask()
            rig.leaveAndComeBack()
            rig.openList(nil)
            #expect(rig.resultRow == nil && rig.host.panel?.highlighted == 0, "\(rig.texts)")
            let first = rig.texts.first
            rig.host.fieldTold(KRRig.element)
            #expect(rig.resultRow != nil && rig.texts.first == first && rig.host.panel?.highlighted == 0, "\(rig.texts)")
        }
    }

    @Test func aMovedHighlightStaysOnItsRowWhenTheRowArrives() async throws {
        try await inEnglish { _, rig in
            try rig.ask()
            rig.leaveAndComeBack()
            rig.openList(nil)
            rig.host.press(FakeHost.down)
            let chosen = try #require(rig.host.panel?.highlighted.map { rig.texts[$0] })
            rig.host.fieldTold(KRRig.element)
            #expect(rig.resultRow != nil, "\(rig.texts)")
            #expect(rig.host.panel?.highlighted.map { rig.texts[$0] } == chosen && rig.host.panel?.highlighted == 2)
        }
    }

    enum Way: String, CaseIterable, Sendable { case enter, tab, optionTwo, click }

    @Test(arguments: Way.allCases)
    func reopeningShowsTheSameConversationWithNoRequest(_ way: Way) async throws {
        try await inEnglish { world, rig in
            try rig.ask()
            let before = try #require(rig.host.panel)
            rig.leaveAndComeBack()
            rig.openList()
            try #require(rig.resultRow != nil && rig.texts.count > 1 && rig.resultRow?.text == rig.texts[1], "\(rig.texts)")
            let (saves, usage, sent) = (world.usageSaves, world.usage, rig.requests)
            switch way {
            case .enter: rig.host.press(FakeHost.down); rig.host.press(FakeHost.enter)
            case .tab: rig.host.press(FakeHost.down); rig.host.press(FakeHost.tab)
            case .optionTwo: rig.host.press(KRRig.optionTwo)
            case .click: rig.host.send(.pick(1))
            }
            _ = rig.host.settle(timeout: 0.3) { false }
            let after = try #require(rig.host.panel)
            let kept = try withoutRequestTime(before.detail)
            #expect(after.rows == before.rows, "\(rig.texts)")
            #expect(after.chat?.title == before.chat?.title && after.detail == kept, "\(String(describing: after.detail))")
            #expect(after.status == .none, "\(after.status)")
            #expect(rig.host.composer.showsReopenedResult && rig.host.composer.phase == .choosing)
            #expect(rig.requests == sent && world.usageSaves == saves && world.usage == usage)
            #expect(rig.host.document.isEmpty)
        }
    }

    @Test func aFirstResultIsNotAReopenedOne() async throws {
        try await inEnglish { _, rig in
            try rig.ask()
            #expect(!rig.host.composer.showsReopenedResult)
            #expect(!rig.store.isEmpty, "the answer on screen isn't kept")
        }
    }

    @Test(arguments: [("1", 0), ("2", 1), ("3", 2)])
    func aDigitInsertsThatVersionAndNothingElse(_ digit: String, _ index: Int) async throws {
        try await inEnglish { _, rig in
            try keptAndListed(rig)
            try rig.reopen()
            rig.host.type(digit)
            #expect(rig.host.document == KRRig.versions[index])
            #expect(rig.host.panel == nil && !rig.host.composer.isComposing)
        }
    }

    @Test(arguments: ["2", "0"])
    func aPickReplacesTheSelectedOldVersion(_ digit: String) async throws {
        try await inEnglish { _, rig in
            try rig.ask()
            rig.host.type("1")
            try #require(rig.host.document == KRRig.versions[0])
            rig.host.selection = 0..<rig.host.document.utf16.count
            rig.openList()
            try rig.reopen()
            #expect(rig.host.document == KRRig.versions[0], "reopening replaced text by itself")
            #expect(!rig.texts.contains { $0.hasPrefix("On the selection") }, "\(rig.texts)")
            #expect(rig.host.panel?.detail?.contains("On the selection") != true)
            rig.host.type(digit)
            #expect(rig.host.document == (digit == "0" ? KRRig.original : KRRig.versions[1]))
        }
    }

    @Test func aFollowUpAfterReopeningCarriesTheKeptRound() async throws {
        try await inEnglish { _, rig in
            try keptAndListed(rig)
            try rig.reopen()
            let sent = rig.requests
            rig.answers(["Three works."])
            rig.host.type("shorter")
            rig.host.press(FakeHost.enter)
            try #require(rig.host.settle { rig.texts.contains { $0.contains("Three works.") } })
            #expect(rig.requests == sent + 1)
            let last = try RASent(try #require(RAStubProtocol.bodies(rig.world.server).last))
            #expect(last.messages.map(\.role) == ["user", "assistant", "user"])
            #expect(KRRig.versions.allSatisfy { last.assistantTexts.first?.contains($0) == true })
            #expect(last.messages.first?.text.contains(KRRig.original) == true && last.lastUser.contains("shorter"))
        }
    }

    @Test func escapeOnAReopenedResultClosesItAndTheRowStays() async throws {
        try await inEnglish { _, rig in
            try keptAndListed(rig)
            try rig.reopen()
            rig.host.press(FakeHost.escape)
            #expect(rig.host.panel == nil && !rig.host.composer.isComposing && rig.host.document.isEmpty)
            rig.openList()
            #expect(rig.resultRow != nil, "\(rig.texts)")
        }
    }

    enum Closing: String, CaseIterable, Sendable { case blur, click, escape, inserted }

    @Test(arguments: Closing.allCases)
    func itDoesNotMatterHowThePanelCloses(_ closing: Closing) async throws {
        try await inEnglish { _, rig in
            try rig.ask()
            switch closing {
            case .blur: rig.leaveAndComeBack()
            case .click: rig.host.send(.pointerDown)
            case .escape: rig.host.press(FakeHost.escape)
            case .inserted:
                rig.host.type("1")
                rig.host.selection = 0..<rig.host.document.utf16.count
            }
            rig.openList()
            #expect(rig.resultRow?.text == "Last @improve · 3 versions", "\(rig.texts)")
        }
    }

    @Test(arguments: [FieldTicket(element: 2), FieldTicket(element: nil, caret: 0..<0), FieldTicket()])
    func anotherFieldHasNoRow(_ ticket: FieldTicket) async throws {
        try await inEnglish { _, rig in
            try rig.ask()
            rig.leaveAndComeBack()
            rig.openList(ticket)
            #expect(rig.resultRow == nil, "\(rig.texts)")
            rig.closeList()
            rig.openList()
            #expect(rig.resultRow != nil, "the premise: it was kept: \(rig.texts)")
        }
    }

    @Test func aFieldNeverToldOrToldNothingHasNoRow() async throws {
        try await inEnglish { _, rig in
            try rig.ask()
            rig.leaveAndComeBack()
            rig.openList(nil)
            #expect(rig.resultRow == nil)
            rig.host.fieldTold(nil)
            #expect(rig.resultRow == nil, "\(rig.texts)")
        }
    }

    @Test func nothingIsKeptWhenTheFieldWasNeverTold() async throws {
        try await inEnglish { _, rig in
            try rig.ask(ticket: nil)
            rig.leaveAndComeBack()
            rig.openList()
            #expect(rig.resultRow == nil && rig.store.isEmpty, "\(rig.texts)")
        }
    }

    static let weChat = "com.tencent.xinWeChat"
    static let caretAtStart = FieldTicket(element: nil, caret: 0..<0)

    @Test func withNoElementTheSameSessionAndCaretShowTheRow() async throws {
        try await withInterfaceLanguage("en") {
            let rig = KRRig(KRWorld(language: "en"), app: Self.weChat)
            try keptAndListed(rig, Self.caretAtStart)
            #expect(rig.resultRow != nil, "\(rig.texts)")
        }
    }

    @Test(arguments: [FieldTicket(caret: 3..<3), FieldTicket(caret: 0..<5), FieldTicket(), FieldTicket(element: 1, caret: 0..<0)])
    func withNoElementAnotherOrUnknownCaretShowsNoRow(_ ticket: FieldTicket) async throws {
        try await withInterfaceLanguage("en") {
            let rig = KRRig(KRWorld(language: "en"), app: Self.weChat)
            try rig.ask(ticket: Self.caretAtStart)
            rig.leaveAndComeBack()
            rig.openList(ticket)
            #expect(rig.resultRow == nil, "\(rig.texts)")
            rig.closeList()
            rig.openList(Self.caretAtStart)
            #expect(rig.resultRow != nil, "the premise: it was kept: \(rig.texts)")
        }
    }

    @Test func withNoElementAnotherSessionShowsNoRowButAnElementDoes() async throws {
        try await withInterfaceLanguage("en") {
            for ticket in [Self.caretAtStart, KRRig.element] {
                let world = KRWorld(language: "en")
                let asking = KRRig(world, app: Self.weChat)
                try asking.ask(ticket: ticket)
                asking.host.send(.blur)
                let other = KRRig(world, app: Self.weChat)
                other.openList(ticket)
                #expect((other.resultRow != nil) == (ticket.element != nil), "\(ticket): \(other.texts)")
                #expect(!world.store.isEmpty)
            }
        }
    }

    @Test func withNoElementTheCaretMovesPastTheInsertedVersion() async throws {
        try await withInterfaceLanguage("en") {
            let world = KRWorld(language: "en")
            world.config.magicChord = KRRig.chord
            let rig = KRRig(world, app: Self.weChat)
            let versions = ["Three it is 👍", "Three o'clock works for me."]
            try rig.ask(versions: versions, ticket: Self.caretAtStart)
            rig.host.type("1")
            try #require(rig.host.document == versions[0])
            let end = versions[0].utf16.count
            rig.host.press(KRRig.chordKey)
            rig.host.fieldTold(FieldTicket(caret: 0..<0))
            try #require(rig.host.composer.isComposing, "the chord didn't open the list")
            #expect(rig.resultRow == nil, "\(rig.texts)")
            rig.closeList()
            rig.host.press(KRRig.chordKey)
            rig.host.fieldTold(FieldTicket(caret: end..<end))
            #expect(rig.resultRow != nil, "\(rig.texts)")
        }
    }

    @Test func theRowGoesAfterTenMinutesAndTheTextLeavesMemory() async throws {
        try await inEnglish { world, rig in
            try rig.ask()
            rig.host.send(.blur)
            try #require(!rig.store.isEmpty)
            world.now += KeptResultStore.life - 1
            rig.host.focus()
            rig.openList()
            #expect(rig.resultRow != nil, "gone at 599 s: \(rig.texts)")
            rig.closeList()
            world.now += 2
            rig.openList()
            #expect(rig.resultRow == nil, "still there at 601 s: \(rig.texts)")
            rig.closeList()
            world.runScheduled()
            #expect(rig.store.isEmpty)
        }
    }

    @Test func theScheduledWorkAloneRemovesTheText() async throws {
        try await inEnglish { world, rig in
            try rig.ask()
            rig.host.send(.blur)
            try #require(!rig.store.isEmpty && !world.scheduled.isEmpty)
            world.now += KeptResultStore.life + 1
            world.runScheduled()
            #expect(rig.store.isEmpty)
        }
    }

    @Test func theTenMinutesRunFromTheLastTimeOnScreen() async throws {
        try await inEnglish { world, rig in
            try rig.ask()
            world.now += KeptResultStore.life * 2
            world.runScheduled()
            #expect(!rig.store.isEmpty, "removed while on screen")
            rig.leaveAndComeBack()
            world.now += KeptResultStore.life - 1
            rig.openList()
            try rig.reopen()
            rig.host.send(.blur)
            world.now += KeptResultStore.life - 1
            world.runScheduled()
            #expect(!rig.store.isEmpty, "reopening didn't start the ten minutes again")
            rig.host.focus()
            rig.openList()
            #expect(rig.resultRow != nil, "\(rig.texts)")
        }
    }

    enum Secret: String, CaseIterable, Sendable { case secureFocus, secureKey, secureModifier, passwordField, secureInput }

    @Test(arguments: Secret.allCases)
    func aPasswordFieldClearsItForGood(_ secret: Secret) async throws {
        try await inEnglish { world, rig in
            try rig.ask()
            rig.host.send(.blur)
            try #require(!rig.store.isEmpty)
            var context = rig.host.context
            context.secure = true
            switch secret {
            case .secureFocus: rig.host.send(.focus(FieldInfo(app: rig.host.app, secure: true)))
            case .secureKey: rig.host.press(KeyEvent(keyCode: 0, characters: "s"), with: context)
            case .secureModifier:
                rig.host.send(.modifiers(ModifierChange(key: .modifier(.shift, .left), modifiers: [.shift, .leftShift], timestamp: 1), context))
            case .passwordField:
                rig.host.focus()
                rig.host.send(.passwordField(true, focus: rig.session.fieldSession))
                rig.host.press(KeyEvent(keyCode: 0, characters: "s"))
            case .secureInput:
                world.secure = true
                rig.host.focus()
                rig.host.press(KeyEvent(keyCode: 0, characters: "s"))
            }
            #expect(rig.store.isEmpty)
            world.secure = false
            rig.host.send(.blur)
            rig.host.focus()
            rig.host.composer.setInputMode(.english)
            rig.openList()
            #expect(rig.resultRow == nil, "it came back: \(rig.texts)")
        }
    }

    @Test func clearingTheStoreRemovesTheRow() async throws {
        try await inEnglish { _, rig in
            try rig.ask()
            rig.host.send(.blur)
            try #require(!rig.store.isEmpty)
            rig.store.clear()
            #expect(rig.store.isEmpty)
            rig.host.focus()
            rig.openList()
            #expect(rig.resultRow == nil, "\(rig.texts)")
        }
    }

    @Test func leftWhileRoundOneComesInNothingIsKept() async throws {
        try await inEnglish { _, rig in
            rig.answers(KRRig.versions)
            rig.start("@improve see you at 3", ticket: KRRig.element)
            rig.leaveAndComeBack()
            _ = rig.host.settle(timeout: 0.3) { false }
            rig.openList()
            #expect(rig.resultRow == nil && rig.store.isEmpty, "\(rig.texts)")
        }
    }

    @Test func leftWhileRoundTwoComesInRoundOneIsKept() async throws {
        try await inEnglish { _, rig in
            try rig.ask()
            rig.answers(["Three works.", "Three it is."])
            rig.host.type("shorter")
            rig.host.press(FakeHost.enter)
            rig.leaveAndComeBack()
            _ = rig.host.settle(timeout: 0.3) { false }
            rig.openList()
            #expect(rig.resultRow?.text == "Last @improve · 3 versions", "\(rig.texts)")
            try rig.reopen()
            #expect(KRRig.versions.allSatisfy(rig.texts.contains), "\(rig.texts)")
            #expect(!rig.texts.contains { $0.contains("shorter") || $0.contains("Three it is.") }, "\(rig.texts)")
        }
    }

    @Test func aFailedRequestKeepsNothing() async throws {
        try await inEnglish { _, rig in
            RAStubProtocol.enqueue(rig.world.server, .status(400))
            rig.start("@improve see you at 3", ticket: KRRig.element)
            _ = rig.host.settle(timeout: 1) { false }
            rig.leaveAndComeBack()
            rig.openList()
            #expect(rig.resultRow == nil && rig.store.isEmpty, "\(rig.texts)")
        }
    }

    @Test func aNewerResultInAnotherFieldReplacesTheOlderOne() async throws {
        try await inEnglish { _, rig in
            try rig.ask()
            rig.leaveAndComeBack()
            let second = FieldTicket(element: 2)
            try rig.ask("@question hello", versions: ["Hi there."], ticket: second)
            rig.leaveAndComeBack()
            rig.openList()
            #expect(rig.resultRow == nil, "\(rig.texts)")
            rig.closeList()
            rig.openList(second)
            #expect(rig.resultRow?.text == "Last @question · 1 answer", "\(rig.texts)")
        }
    }

    @Test func typedTextHidesTheRowUntilItIsDeleted() async throws {
        try await inEnglish { _, rig in
            try keptAndListed(rig)
            try #require(rig.resultRow != nil, "\(rig.texts)")
            rig.host.type("i")
            #expect(rig.resultRow == nil, "\(rig.texts)")
            rig.host.press(KRRig.delete)
            #expect(rig.resultRow != nil && rig.texts.dropFirst().first == rig.resultRow?.text, "\(rig.texts)")
        }
    }

    @Test func noRowWhereAIIsOff() async throws {
        try await inEnglish { world, rig in
            try rig.ask()
            rig.leaveAndComeBack()
            world.config.appProfiles["com.example.editor"] = AppProfile(noAI: true)
            rig.openList()
            #expect(rig.resultRow == nil, "\(rig.texts)")
            rig.closeList()
            world.config.appProfiles = [:]
            rig.leaveAndComeBack()
            rig.openList()
            #expect(rig.resultRow != nil, "the premise: it was kept: \(rig.texts)")
        }
    }

    @Test func theSameElementNumberInAnotherAppShowsNoRow() async throws {
        try await inEnglish { _, rig in
            try rig.ask()
            rig.host.send(.blur)
            try #require(!rig.store.isEmpty)
            rig.host.app = "com.example.other"
            rig.host.focus()
            rig.openList()
            #expect(rig.resultRow == nil, "\(rig.texts)")
        }
    }

    @Test(arguments: ["com.apple.Terminal", "com.1password.1password"])
    func terminalsAndPasswordManagersOrdinaryFieldsAreAsAnywhere(_ app: String) async throws {
        try await withInterfaceLanguage("en") {
            let rig = KRRig(KRWorld(language: "en"), app: app)
            rig.host.terminal = app.hasSuffix("Terminal")
            rig.host.focus()
            try keptAndListed(rig)
            #expect(rig.resultRow != nil, "\(rig.texts)")
        }
    }

    @Test func withKeyHintsOffTheRowHasNoDigit() async throws {
        try await inEnglish { world, rig in
            world.config.keyHints = false
            try keptAndListed(rig)
            #expect(rig.resultRow != nil && rig.resultRow?.label == "", "\(rig.texts)")
        }
    }

    enum Kept: String, CaseIterable, Sendable { case question, translate, reply, prompt, rewriteAsTyped }

    @Test(arguments: Kept.allCases)
    func everyAICommandsResultIsKept(_ kind: Kept) async throws {
        try await inEnglish { world, rig in
            world.config.customCommands = [CustomCommand(name: "tidy", type: .prompt, prompt: "Tidy this: {input}")]
            let expected: String
            switch kind {
            case .question:
                expected = "Last @question · 1 answer"
                try rig.ask("@question hello", versions: ["Hi there."])
            case .translate:
                expected = "Last @translate · "
                try rig.ask("@translate 你好", versions: ["Hello there."])
            case .reply:
                expected = "Last @reply · 2 answers"
                rig.replies(["Sure, see you.", "Yes, that works."])
                rig.start("@reply say yes", ticket: KRRig.element)
                try rig.finish()
            case .prompt:
                expected = "Last @tidy · 2 versions"
                try rig.ask("@tidy see you at 3", versions: ["See you at three.", "Meet at three."])
            case .rewriteAsTyped:
                expected = "Last @improve · "
                rig.host.document = "this sentence have a error"
                rig.host.selection = 0..<rig.host.document.utf16.count
                rig.answers(["This sentence contains an error."])
                rig.start("@improve more formal", ticket: KRRig.element)
                try #require(rig.host.settle { rig.host.composer.phase == .choosing }, "\(rig.host.composer.phase)")
            }
            rig.leaveAndComeBack()
            rig.host.selection = nil
            rig.host.document = ""
            rig.openList()
            #expect(rig.resultRow?.text.hasPrefix(expected) == true, "\(rig.texts)")
        }
    }

    @Test func aPickAfterReopeningAReplyReplacesTheSelectedOldOne() async throws {
        try await inEnglish { _, rig in
            let replies = ["Sure, see you.", "Yes, that works."]
            rig.replies(replies)
            rig.start("@reply say yes", ticket: KRRig.element)
            try rig.finish()
            rig.host.type("1")
            try #require(rig.host.document == replies[0])
            rig.host.selection = 0..<rig.host.document.utf16.count
            rig.openList()
            try rig.reopen()
            rig.host.type("2")
            #expect(rig.host.document == replies[1])
        }
    }

    enum NotKept: String, CaseIterable, Sendable { case open, program, reminder, typing }

    func use(_ kind: NotKept, _ rig: KRRig) {
        switch kind {
        case .open: rig.start("@open notes", ticket: KRRig.element)
        case .program: rig.start("@shout hello", ticket: KRRig.element)
        case .reminder: rig.start("@reminder buy milk tomorrow", ticket: KRRig.element)
        case .typing:
            rig.host.composer.setInputMode(.chinese)
            rig.host.type("ni")
            rig.host.fieldTold(KRRig.element)
            rig.host.press(FakeHost.space)
        }
        _ = rig.host.settle(timeout: 0.5) { false }
    }

    @Test(arguments: NotKept.allCases)
    func whatIsNotAnAIResultIsNotKept(_ kind: NotKept) async throws {
        try await inEnglish { world, rig in
            world.config.customCommands = [CustomCommand(name: "shout", type: .run, argv: ["/bin/echo"])]
            use(kind, rig)
            #expect(rig.store.isEmpty)
            rig.leaveAndComeBack()
            rig.openList()
            #expect(rig.resultRow == nil, "\(rig.texts)")
        }
    }

    @Test(arguments: NotKept.allCases)
    func whatIsNotAnAIResultDoesNotReplaceOne(_ kind: NotKept) async throws {
        try await inEnglish { world, rig in
            world.config.customCommands = [CustomCommand(name: "shout", type: .run, argv: ["/bin/echo"])]
            try rig.ask()
            rig.leaveAndComeBack()
            use(kind, rig)
            rig.host.send(.cancel)
            rig.leaveAndComeBack()
            rig.host.document = ""
            rig.openList()
            #expect(rig.resultRow?.text == "Last @improve · 3 versions", "\(rig.texts)")
        }
    }

    @Test func hiddenItemsAndTheChangedPlaceholderMarkAreAsBefore() async throws {
        try await inEnglish { world, rig in
            world.config.redaction = RedactionSettings(enabled: true, customWords: ["Phoenix", "Atlas"])
            try rig.ask("@improve tell Phoenix and Atlas hi", versions: ["Say hi to WORD_77 today.", "Greet them both."])
            let before = try #require(rig.host.panel)
            func marked(_ panel: PanelModel) -> Bool { String(describing: panel).contains("⚠ placeholder changed") }
            try #require(marked(before) && String(describing: before).contains("2 items hidden from the AI"),
                         "the premise: \(before)")
            rig.leaveAndComeBack()
            RAStubProtocol.enqueue(world.server, .status(400))
            rig.start("@improve nothing hidden", ticket: FieldTicket(element: 2))
            _ = rig.host.settle(timeout: 1) { false }
            rig.leaveAndComeBack()
            rig.openList()
            try rig.reopen()
            let after = try #require(rig.host.panel)
            let kept = try withoutRequestTime(before.detail)
            try #require(kept?.contains("2 items hidden from the AI") == true, "\(String(describing: before.detail))")
            #expect(after.rows == before.rows && after.detail == kept, "\(String(describing: after.detail))")
            #expect(marked(after) && String(describing: after).contains("2 items hidden from the AI"), "\(after)")
        }
    }

    @Test func aCustomTriggerAndARenamedCommandShowOnTheRow() async throws {
        try await inEnglish { world, rig in
            world.config.commandTrigger = "~"
            world.config.presetCommands["improve"] = PresetOverride(name: "polish")
            rig.answers(KRRig.versions)
            rig.start("~polish see you at 3", ticket: KRRig.element)
            try rig.finish()
            rig.leaveAndComeBack()
            rig.host.press(KRRig.tilde)
            rig.host.fieldTold(KRRig.element)
            #expect(rig.resultRow?.text == "Last ~polish · 3 versions", "\(rig.texts)")
        }
    }

    static let fields: [(asked: FieldTicket, now: FieldTicket, sameSession: Bool, same: Bool)] = [
        (FieldTicket(element: 1), FieldTicket(element: 1), true, true),
        (FieldTicket(element: 1), FieldTicket(element: 1), false, true),
        (FieldTicket(element: 1, caret: 0..<0), FieldTicket(element: 1, caret: 9..<9), false, true),
        (FieldTicket(element: 1), FieldTicket(element: 2), true, false),
        (FieldTicket(element: 1, caret: 0..<0), FieldTicket(element: 2, caret: 0..<0), true, false),
        (FieldTicket(element: 1, caret: 0..<0), FieldTicket(caret: 0..<0), true, false),
        (FieldTicket(caret: 0..<0), FieldTicket(element: 1, caret: 0..<0), true, false),
        (FieldTicket(caret: 4..<4), FieldTicket(caret: 4..<4), true, true),
        (FieldTicket(caret: 4..<4), FieldTicket(caret: 4..<4), false, false),
        (FieldTicket(caret: 4..<4), FieldTicket(caret: 5..<5), true, false),
        (FieldTicket(caret: 4..<4), FieldTicket(caret: 4..<6), true, false),
        (FieldTicket(caret: 4..<4), FieldTicket(), true, false),
        (FieldTicket(), FieldTicket(caret: 4..<4), true, false),
        (FieldTicket(), FieldTicket(), true, false),
        (FieldTicket(), FieldTicket(), false, false),
    ]

    @Test(arguments: fields.indices)
    func theSameFieldTable(_ index: Int) {
        let row = Self.fields[index]
        #expect(row.now.isSameField(as: row.asked, sameSession: row.sameSession) == row.same, "\(row)")
    }
}

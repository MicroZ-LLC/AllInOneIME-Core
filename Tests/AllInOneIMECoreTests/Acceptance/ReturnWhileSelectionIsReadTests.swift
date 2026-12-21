import Testing
@testable import AllInOneIMECore
import AllInOneIMETestSupport

@Suite(.serialized)
struct ReturnWhileSelectionIsReadTests {
    typealias Field = OneAtKeyAloneTests.Field

    static let note = "Reading the selection…"
    static let keypadEnter = KeyEvent(keyCode: VirtualKey.keypadEnter, characters: "\u{3}")

    func pending(selected: Bool, typing text: String = "") -> Field {
        let field = OneAtKeyAloneTests().field("@")
        field.host.document = "hello there"
        field.host.selection = selected ? 0..<11 : nil
        field.host.selectionReadsWait = true
        var told = field.host.context
        told.selection = nil
        told.selectionFollows = true
        told.beforeCaret = .unknown
        field.host.press(FakeHost.at, with: told)
        field.host.type(text)
        #expect(field.composer.selectionPending)
        return field
    }

    func says(_ host: FakeHost, _ note: String = ReturnWhileSelectionIsReadTests.note) -> Bool {
        host.panel?.detail?.contains(note) == true
    }

    func quiet(_ field: Field) {
        field.host.settle(timeout: 0.3) { false }
    }

    func expectStillWaiting(_ field: Field, draft: String, _ way: String) {
        quiet(field)
        #expect(field.composer.selectionPending, "\(way): still waiting")
        #expect(field.composer.draft == draft && field.host.document == "hello there", "\(way): \(field.composer.draft) | \(field.host.document)")
        #expect(!field.composer.isLevelTwo && field.composer.draftCommand == nil, "\(way): no command picked or run")
        #expect(field.model.requests.isEmpty && field.ran.withLock { $0 }.isEmpty && field.host.platformActions.isEmpty, "\(way)")
    }

    func expectImprovedOnce(_ field: Field, _ way: String) {
        #expect(field.host.settle(timeout: 5) { !field.model.requests.isEmpty }, "\(way): runs on the selection")
        quiet(field)
        #expect(field.composer.isLevelTwo && field.composer.activeCommand == .improve, "\(way): \(field.composer.draft)")
        #expect(field.model.requests.count == 1, "\(way): once: \(field.model.requests.count)")
        #expect(field.model.requests.first?.prompt.contains("hello there") == true, "\(way)")
        #expect(field.host.document == "hello there" && !says(field.host), "\(way): \(field.host.document)")
    }

    var repeats: [(String, (Field) -> Void)] {
        [
            ("Return", { $0.host.press(FakeHost.enter) }),
            ("keypad Enter", { $0.host.press(Self.keypadEnter) }),
            ("Tab", { $0.host.press(FakeHost.tab) }),
            ("Option-Space", {
                $0.composer.actionKey = .optionSpace
                $0.host.press(optionSpace)
            }),
            ("Option tap", {
                $0.composer.actionKey = .optionTap
                self.tapOption($0.host)
            }),
            ("a click", { $0.host.send(.pick(0)) }),
        ]
    }

    func tapOption(_ host: FakeHost) {
        host.modifiers(ModifierChange(key: .modifier(.option, .left), modifiers: [.option, .leftOption], timestamp: 100))
        host.modifiers(ModifierChange(key: .modifier(.option, .left), modifiers: [], timestamp: 100.1))
    }

    @Test func thePanelSaysItIsReadingUntilTheReadLands() async {
        await withInterfaceLanguage("en") {
            for selected in [true, false] {
                let field = pending(selected: selected)
                #expect(says(field.host), "from the key: \(field.host.panel?.detail ?? "nil")")
                field.host.press(FakeHost.down)
                #expect(says(field.host), "after ↓: \(field.host.panel?.detail ?? "nil")")
                field.host.type("hello")
                #expect(says(field.host), "after typing: \(field.host.panel?.detail ?? "nil")")
                field.host.press(FakeHost.enter)
                #expect(says(field.host), "after Return: \(field.host.panel?.detail ?? "nil")")

                let lands = pending(selected: selected)
                lands.host.answerFieldReads()
                #expect(lands.host.panel != nil && !says(lands.host), "landed: \(lands.host.panel?.detail ?? "nil")")

                let givesUp = pending(selected: selected)
                givesUp.host.selectionReadsGiveUp()
                #expect(givesUp.host.panel != nil && !says(givesUp.host), "gave up: \(givesUp.host.panel?.detail ?? "nil")")
            }
        }
    }

    @Test func thePanelSaysNothingWhenNoReadIsPending() async {
        await withInterfaceLanguage("en") {
            for selected in [true, false] {
                let field = OneAtKeyAloneTests().field("@", selected: selected ? "hello there" : nil)
                field.host.press(FakeHost.at)
                #expect(!field.composer.selectionPending && field.host.panel != nil)
                #expect(!says(field.host), "told with the key: \(field.host.panel?.detail ?? "nil")")
                field.host.type("hi")
                #expect(!says(field.host))
            }
        }
    }

    @Test func thePanelSaysItInChinese() async {
        await withInterfaceLanguage("zh") {
            let host = OneAtTests().reading(selected: true)
            #expect(says(host, "正在读取选中的文字…"), "\(host.panel?.detail ?? "nil")")
            host.answerFieldReads()
            #expect(host.panel != nil && !says(host, "正在读取选中的文字…"), "\(host.panel?.detail ?? "nil")")
        }
    }

    @Test func pressingAgainKeepsWaitingAndRunsOnceOnTheSelection() async {
        await withInterfaceLanguage("en") {
            for (way, again) in repeats {
                let field = pending(selected: true)
                field.host.press(FakeHost.enter)
                again(field)
                again(field)
                expectStillWaiting(field, draft: "@", way)
                field.host.answerFieldReads()
                expectImprovedOnce(field, way)
            }
        }
    }

    @Test func pressingAgainThenGivingUpDoesTheRowReturnWasPressedOn() async {
        await withInterfaceLanguage("en") {
            for (way, again) in repeats where way != "a click" {
                let field = pending(selected: false)
                field.host.press(FakeHost.down)
                let second = field.rows.count > 1 ? OneAtKeyAloneTests.command(field.rows[1]) : nil
                field.host.press(FakeHost.enter)
                again(field)
                expectStillWaiting(field, draft: "@", way)
                field.host.selectionReadsGiveUp()
                quiet(field)
                #expect(second != nil && field.composer.draftCommand == second, "\(way): \(field.composer.draft)")
                #expect(field.composer.draft == "@" + (second?.name ?? "-") + " " && field.host.document == "hello there", "\(way)")
                #expect(!field.composer.isLevelTwo && field.model.requests.isEmpty && !says(field.host), "\(way)")
            }
        }
    }

    @Test func anAIRowPressedTwiceIsSentOnceWhenTheReadGivesUp() async {
        await withInterfaceLanguage("en") {
            let field = pending(selected: false, typing: "hello")
            #expect(field.rows.first == .write(.question), "\(field.rows.map(\.id))")
            field.host.press(FakeHost.enter)
            field.host.press(FakeHost.enter)
            expectStillWaiting(field, draft: "@hello", "Return twice")
            field.host.selectionReadsGiveUp()
            #expect(field.host.settle(timeout: 5) { !field.model.requests.isEmpty })
            quiet(field)
            #expect(field.composer.isLevelTwo && field.composer.activeCommand == .question)
            #expect(field.model.requests.count == 1, "\(field.model.requests.count)")
        }
    }

    @Test func aModifierAloneDoesNotEndTheWait() async {
        await withInterfaceLanguage("en") {
            let modifiers: [(String, Key, KeyModifiers)] = [
                ("Shift", .modifier(.shift, .left), [.shift, .leftShift]),
                ("Command", .modifier(.command, .left), [.command, .leftCommand]),
            ]
            for (way, key, down) in modifiers {
                let field = pending(selected: true)
                field.host.press(FakeHost.enter)
                field.host.modifiers(ModifierChange(key: key, modifiers: down, timestamp: 100))
                expectStillWaiting(field, draft: "@", "\(way) down")
                field.host.modifiers(ModifierChange(key: key, modifiers: [], timestamp: 100.1))
                expectStillWaiting(field, draft: "@", "\(way) up")
                field.host.answerFieldReads()
                expectImprovedOnce(field, way)
            }
        }
    }

    @Test func aLetterTypedOnTakesTheReturnBack() async {
        await withInterfaceLanguage("en") {
            for (selected, typed) in [(true, ""), (false, ""), (true, "hello"), (false, "hello")] {
                let way = "selected \(selected) \"\(typed)\""
                let field = pending(selected: selected, typing: typed)
                field.host.press(FakeHost.enter)
                #expect(field.host.press(k("x")), "\(way): taken")
                expectStillWaiting(field, draft: "@" + typed + "x", way)
                field.host.answerFieldReads()
                quiet(field)
                #expect(field.composer.selection?.text == (selected ? "hello there" : nil), "\(way): the selection joins the list")
                #expect(field.composer.draft == "@" + typed + "x" && field.composer.draftCommand == nil, "\(way): \(field.composer.draft)")
                #expect(!field.composer.isLevelTwo && field.model.requests.isEmpty && field.host.document == "hello there", "\(way)")
            }
        }
    }

    @Test func backspaceAndArrowsTakeTheReturnBack() async {
        await withInterfaceLanguage("en") {
            let edit = pending(selected: true, typing: "hello")
            edit.host.press(FakeHost.enter)
            edit.host.press(backspaceKey)
            expectStillWaiting(edit, draft: "@hell", "⌫")
            edit.host.answerFieldReads()
            quiet(edit)
            #expect(edit.composer.draft == "@hell" && !edit.composer.isLevelTwo && edit.model.requests.isEmpty)
            #expect(edit.composer.selection?.text == "hello there")

            for (way, key) in [("↓", FakeHost.down), ("↑", FakeHost.up)] {
                let field = pending(selected: false)
                field.host.press(FakeHost.enter)
                let count = field.rows.count
                field.host.press(key)
                #expect(field.composer.oneAtHighlighted == (key == FakeHost.down ? 1 : count - 1), "\(way): moved at once")
                expectStillWaiting(field, draft: "@", way)
                field.host.selectionReadsGiveUp()
                quiet(field)
                #expect(field.composer.draft == "@" && field.composer.draftCommand == nil, "\(way): \(field.composer.draft)")
                #expect(!field.composer.isLevelTwo && field.model.requests.isEmpty, "\(way)")
            }
        }
    }

    func seen(_ field: Field) -> [String] {
        quiet(field)
        let composer = field.composer
        return [field.host.document, field.host.marked, composer.draft, String(describing: field.host.selection),
                String(composer.isComposing), String(composer.isLevelTwo), composer.draftCommand?.name ?? "-",
                String(composer.selectionPending), String(field.model.requests.count), field.ran.withLock { $0 }.joined()]
    }

    @Test func aKeyThatEndsTheReadTakesTheReturnBackFirst() async {
        await withInterfaceLanguage("en") {
            let keys = [("Space", FakeHost.space), (",", k(",")), ("(", k("(")), ("→", FakeHost.right)]
            for (name, key) in keys {
                for (selected, typed) in [(false, ""), (false, "hello"), (true, "hello")] {
                    let way = "\(name) selected \(selected) \"\(typed)\""
                    let plain = pending(selected: selected, typing: typed)
                    plain.host.appTypesKeys = true
                    let plainHandled = plain.host.press(key)
                    let field = pending(selected: selected, typing: typed)
                    field.host.appTypesKeys = true
                    field.host.press(FakeHost.enter)
                    #expect(field.host.press(key) == plainHandled, "\(way)")
                    #expect(seen(field) == seen(plain), "\(way): \(seen(field)) / \(seen(plain))")
                    field.host.answerFieldReads()
                    #expect(seen(field)[5] == "false" && seen(field)[6] == "-" && field.model.requests.isEmpty, "\(way)")
                }
            }
        }
    }

    @Test func aValueRowsReturnIsDoneBeforeTheNextKey() async {
        await withInterfaceLanguage("en") {
            for (name, key, typed) in [("x", k("x"), "x"), ("Space", FakeHost.space, " ")] {
                let field = pending(selected: false)
                field.composer.draft += "3*7"
                #expect(field.rows.first == .value("21"), "\(field.rows.map(\.id))")
                field.host.appTypesKeys = true
                field.host.press(FakeHost.enter)
                field.host.press(key)
                quiet(field)
                #expect(field.host.document == "hello there21" + typed, "\(name): \(field.host.document)")
                #expect(!field.composer.isComposing && !field.composer.selectionPending && field.model.requests.isEmpty, "\(name)")
            }
        }
    }

    @Test func escapeTakesTheReturnsPlace() async {
        await withInterfaceLanguage("en") {
            for (selected, typed) in [(true, ""), (false, ""), (true, "hello"), (false, "hello")] {
                let way = "selected \(selected) \"\(typed)\""
                let plain = pending(selected: selected, typing: typed)
                plain.host.press(FakeHost.escape)
                plain.host.answerFieldReads()
                let field = pending(selected: selected, typing: typed)
                field.host.press(FakeHost.enter)
                #expect(field.host.press(FakeHost.escape), "\(way): taken")
                field.host.answerFieldReads()
                #expect(seen(field) == seen(plain), "\(way): \(seen(field)) / \(seen(plain))")
                #expect(!field.composer.isComposing && !field.composer.isLevelTwo && field.model.requests.isEmpty, "\(way)")
            }
        }
    }

    @Test func aParkedKeyThatNeedsNoSelectionIsDoneBeforeALetter() async {
        await withInterfaceLanguage("en") {
            let plain = OneAtKeyAloneTests().field("@")
            plain.host.document = "hello there"
            plain.host.appTypesKeys = true
            plain.host.type("@hello")
            #expect(!plain.composer.selectionPending)
            plain.host.press(FakeHost.escape)
            plain.host.press(k("x"))
            let cases: [(String, [KeyEvent], String)] = [
                ("Esc", [FakeHost.escape], plain.host.document),
                ("Return, Esc", [FakeHost.enter, FakeHost.escape], plain.host.document),
                ("Shift-Return", [shiftEnterKey], "hello there@hellox"),
            ]
            for (way, keys, expected) in cases {
                let field = pending(selected: false, typing: "hello")
                field.host.appTypesKeys = true
                for key in keys { field.host.press(key) }
                field.host.press(k("x"))
                quiet(field)
                #expect(field.host.document == expected, "\(way): \(field.host.document)")
                #expect(!field.composer.isComposing && !field.composer.selectionPending, "\(way): \(field.composer.draft)")
                field.host.answerFieldReads()
                quiet(field)
                #expect(field.host.document == expected && field.model.requests.isEmpty, "\(way): \(field.host.document)")
            }
        }
    }

    @Test func leavingTheFieldWithAReturnOnAnAIRowSendsNothing() async {
        await withInterfaceLanguage("en") {
            for (selected, typed) in [(false, "hello"), (true, "hello"), (true, "")] {
                let way = "selected \(selected) \"\(typed)\""
                let field = pending(selected: selected, typing: typed)
                field.host.press(FakeHost.enter)
                field.host.send(.blur)
                field.host.answerFieldReads()
                quiet(field)
                #expect(field.model.requests.isEmpty && field.ran.withLock { $0 }.isEmpty, "\(way): \(field.model.requests.count)")
                #expect(!field.composer.isLevelTwo && !field.composer.isComposing && field.composer.activeCommand == nil, "\(way)")
                if !selected { #expect(field.host.document == "hello there@hello", "\(way): \(field.host.document)") }
                #expect(field.host.platformActions.isEmpty, "\(way)")
            }
        }
    }

    @Test func typingOnWithNothingParkedAndAnAppThatAnswersAtOnceAreAsBefore() async {
        await withInterfaceLanguage("en") {
            let typing = pending(selected: true)
            typing.host.type("x")
            expectStillWaiting(typing, draft: "@x", "typing on")
            typing.host.answerFieldReads()
            #expect(typing.composer.selection?.text == "hello there" && typing.composer.draft == "@x")

            let atOnce = OneAtKeyAloneTests().field("@", selected: "hello there")
            var told = atOnce.host.context
            told.selection = nil
            told.selectionFollows = true
            atOnce.host.press(FakeHost.at, with: told)
            #expect(!atOnce.composer.selectionPending && !says(atOnce.host))
            atOnce.host.press(FakeHost.enter)
            expectImprovedOnce(atOnce, "answered at once")
        }
    }
}

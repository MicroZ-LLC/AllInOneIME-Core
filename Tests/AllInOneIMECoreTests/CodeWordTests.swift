import Foundation
import Testing
@testable import AllInOneIMECore
import AllInOneIMETestSupport

@Suite(.serialized, SuggestionsOneAtATime())
struct CodeWordTests {
    func inEnglish(_ body: () throws -> Void) async rethrows { try await withInterfaceLanguage("en", body) }

    static func coding() throws -> SuggestionsWorld {
        let world = SuggestionsWorld()
        world.addCode("python", packs: [try SuggestionsCodingAcceptanceTests.pack("python")])
        return world
    }

    static func texts(_ field: SuggestionsField) -> [String] { field.rows.map(\.text) }

    static func committed(_ field: SuggestionsField, since start: Int = 0) -> [String] {
        field.host.outputs.dropFirst(start).compactMap { if case let .commit(text) = $0 { text } else { nil } }
    }

    static let commandS = KeyEvent(keyCode: 0x01, characters: "s", charactersIgnoringModifiers: "s", modifiers: .command)

    @Test func theWordIsHeldAsMarkedTextAndTheRowsFollowIt() async throws {
        try await inEnglish {
            let field = try Self.coding().codeField()
            for letter in "pri" { #expect(field.press(SuggestionKeys.key(letter)), "\(letter): the input method's") }
            #expect(field.host.preedit == "pri" && field.document.isEmpty, "\(field)")
            #expect(field.settle { Self.texts(field) == ["print"] }, "\(field)")
            let lines = field.host.outputs.compactMap { output -> String? in
                if case let .panel(model?) = output, let input = model.input { return "\(input.text) \(input.caret ?? -1)" } else { return nil }
            }
            #expect(Array(Set(lines)).sorted() == ["p 1", "pr 2", "pri 3"], "\(lines)")
            #expect(Self.committed(field).isEmpty)
            field.type("nt_A2")
            #expect(field.host.preedit == "print_A2" && field.document.isEmpty && field.rows.isEmpty, "\(field)")
        }
    }

    @Test func aDigitGoesOnWithAWordButStartsNone() async throws {
        try await inEnglish {
            let field = try Self.coding().codeField()
            field.type("x1")
            #expect(field.host.preedit == "x1" && field.document.isEmpty, "\(field)")
            #expect(!field.press(SuggestionKeys.space) && field.document == "x1 ")
            #expect(!field.press(SuggestionKeys.digit(4)) && !field.press(SuggestionKeys.space))
            for character in "#12" { #expect(!field.press(SuggestionKeys.key(character)), "\(character): the app's") }
            #expect(field.document == "x1 4 #12" && field.host.preedit.isEmpty, "\(field)")
            field.type(" _x")
            #expect(field.host.preedit == "_x", "\(field)")
        }
    }

    @Test func upAndDownMoveTheChosenRowWithTheWordStillMarked() async throws {
        try await inEnglish {
            let field = try Self.coding().codeField()
            field.type("de")
            #expect(field.settle { field.rows.map(\.comment) == ["function", "keyword"] }, "\(field)")
            #expect(field.host.panel?.highlighted == 0, "the first row chosen from the start")
            #expect(field.press(SuggestionKeys.down) && field.host.panel?.highlighted == 1)
            #expect(field.host.preedit == "de" && field.document.isEmpty, "\(field)")
            #expect(field.press(SuggestionKeys.up) && field.host.panel?.highlighted == 0 && field.host.preedit == "de")
            #expect(field.press(SuggestionKeys.down) && field.press(SuggestionKeys.enter))
            #expect(field.document == "def" && field.host.preedit.isEmpty && field.rows.isEmpty, "the keyword chosen: \(field)")
        }
    }

    @Test func tabAndReturnPutTheChosenRowInInPlaceOfTheWord() async throws {
        try await inEnglish {
            let field = try Self.coding().codeField()
            field.type("pr")
            #expect(field.settle { Self.texts(field) == ["print"] }, "\(field)")
            let before = field.host.outputs.count
            #expect(field.press(SuggestionKeys.tab))
            #expect(field.document == "print()" && field.host.preedit.isEmpty && field.rows.isEmpty, "\(field)")
            #expect(Self.committed(field, since: before) == ["print()"], "\(Self.committed(field, since: before))")
            let moves = field.host.outputs.dropFirst(before).compactMap { output -> String? in
                if case let .moveCaret(back, after) = output { return "\(back) \(after ?? "")" } else { return nil }
            }
            #expect(moves == ["1 print()"], "\(moves)")

            let indented = try Self.coding().codeField()
            indented.host.document = "class A:\n    "
            indented.type("de")
            #expect(indented.settle { indented.rows.first?.comment == "function" }, "\(indented)")
            #expect(indented.press(SuggestionKeys.enter))
            #expect(indented.document == "class A:\n    def ():\n        " && indented.host.preedit.isEmpty,
                    "\(indented.document.debugDescription)")
        }
    }

    @Test func afterAMarkTheWordIsWhatFollowsIt() async throws {
        try await inEnglish {
            let field = try Self.coding().codeField()
            field.type("x.con")
            #expect(field.document == "x." && field.host.preedit == "con", "\(field)")
            #expect(field.settle { Self.texts(field) == ["continue"] }, "\(field)")
            #expect(field.press(SuggestionKeys.tab))
            #expect(field.document == "x.continue", "\(field)")
        }
    }

    @Test func theFieldsWordsWhileAWordIsHeld() async throws {
        try await inEnglish {
            #expect(CodingRows.words(FieldText(before: "counter = 1\ncount", after: "")) == ["counter"])
            let field = try Self.coding().codeField()
            field.host.document = "counter = 1\n"
            field.type("cou")
            field.pause(1)
            #expect(field.host.fieldReads == 1 && field.host.preedit == "cou", "\(field)")
            #expect(field.settle { Self.texts(field) == ["counter"] }, "\(field)")
            #expect(field.press(SuggestionKeys.tab) && field.document == "counter = 1\ncounter", "\(field)")
        }
    }

    @Test func rightAndEscPutTheWordInAsTypedAndHideTheRows() async throws {
        try await inEnglish {
            for key in [SuggestionKeys.right, SuggestionKeys.escape] {
                let field = try Self.coding().codeField()
                field.type("pr")
                #expect(field.settle { !field.rows.isEmpty }, "\(field)")
                #expect(field.press(key), "\(key.key): the rows'")
                #expect(field.document == "pr" && field.host.preedit.isEmpty && field.rows.isEmpty, "\(key.key): \(field)")
                #expect(!field.press(key), "\(key.key): the next is the app's")

                let on = try Self.coding().codeField()
                on.type("pr")
                #expect(on.settle { !on.rows.isEmpty } && on.press(key))
                on.type("i")
                #expect(on.document == "pr" && on.host.preedit == "i", "\(key.key): \(on)")
                #expect(on.settle { Self.texts(on) == ["print"] }, "\(key.key): \(on)")
                #expect(on.press(SuggestionKeys.tab) && on.document == "print()", "\(key.key): \(on)")
            }
        }
    }

    @Test func theTriggerRightAfterTheWordIsText() async throws {
        try await inEnglish {
            let field = try Self.coding().codeField()
            field.type("user")
            #expect(!field.press(FakeHost.at) && field.document == "user@" && !field.host.composer.isComposing, "\(field)")

            let escaped = try Self.coding().codeField()
            escaped.type("pr")
            #expect(escaped.settle { !escaped.rows.isEmpty } && escaped.press(SuggestionKeys.escape))
            #expect(!escaped.press(FakeHost.at) && escaped.document == "pr@" && !escaped.host.composer.isComposing, "\(escaped)")
        }
    }

    @Test func aKeyThatEndsTheWordPutsItInThenIsTheApps() async throws {
        try await inEnglish {
            let keys: [(KeyEvent, String)] = [
                (SuggestionKeys.space, " "), (SuggestionKeys.key("."), "."), (SuggestionKeys.key("("), "("),
                (SuggestionKeys.key("\""), "\""), (SuggestionKeys.key(":"), ":"), (SuggestionKeys.key("-"), "-"),
                (SuggestionKeys.up, ""), (SuggestionKeys.down, ""), (SuggestionKeys.left, ""), (SuggestionKeys.home, ""),
                (SuggestionKeys.enter, ""), (SuggestionKeys.tab, ""), (SuggestionKeys.shiftTab, ""), (Self.commandS, ""),
            ]
            for (key, typed) in keys {
                let field = try Self.coding().codeField()
                field.type("xq")
                #expect(field.host.preedit == "xq" && field.rows.isEmpty, "no rows for it: \(field)")
                let before = field.host.outputs.count
                #expect(!field.press(key), "\(key.key) \(key.characters.debugDescription): the app's")
                #expect(Self.committed(field, since: before) == ["xq"] && field.document == "xq" + typed && field.host.preedit.isEmpty,
                        "\(key.key) \(key.characters.debugDescription): \(field)")
            }
            let field = try Self.coding().codeField()
            field.type("pr")
            #expect(field.settle { !field.rows.isEmpty })
            #expect(!field.press(SuggestionKeys.key("(")) && field.document == "pr(" && field.rows.isEmpty, "\(field)")
        }
    }

    @Test func backspaceTakesTheWordsLastCharacterBack() async throws {
        try await inEnglish {
            let field = try Self.coding().codeField()
            field.host.document = "a = "
            field.type("pri")
            #expect(field.settle { Self.texts(field) == ["print"] }, "\(field)")
            #expect(field.press(SuggestionKeys.backspace) && field.host.preedit == "pr", "\(field)")
            #expect(field.settle { Self.texts(field) == ["print"] }, "the rows for what is held: \(field)")
            #expect(field.press(SuggestionKeys.backspace) && field.host.preedit == "p" && field.rows.isEmpty, "\(field)")
            #expect(field.press(SuggestionKeys.backspace) && field.host.preedit.isEmpty && !field.host.composer.isComposing, "\(field)")
            #expect(!field.press(SuggestionKeys.backspace), "the next ⌫ is the app's")
            #expect(Self.committed(field).isEmpty && field.document == "a = ", "\(field)")
        }
    }

    @Test func theWordGoesInAsTypedWhenTheFieldIsLeft() async throws {
        try await inEnglish {
            let world = try Self.coding()
            let left = world.codeField()
            left.type("pri")
            let before = left.host.outputs.count
            left.host.send(.blur)
            #expect(Self.committed(left, since: before) == ["pri"] && left.document == "pri" && left.host.preedit.isEmpty, "\(left)")

            let clicked = world.codeField()
            clicked.type("pri")
            #expect(clicked.settle { !clicked.rows.isEmpty })
            clicked.host.send(.commit)
            #expect(clicked.document == "pri" && clicked.host.preedit.isEmpty && clicked.rows.isEmpty, "\(clicked)")

            let shifted = world.codeField()
            shifted.type("pr")
            #expect(shifted.settle { !shifted.rows.isEmpty })
            shifted.tapShift()
            #expect(shifted.host.composer.input != .code, "\(shifted.host.composer.input)")
            #expect(shifted.document == "pr" && shifted.host.preedit.isEmpty && shifted.rows.isEmpty, "\(shifted)")
            #expect(!shifted.press(SuggestionKeys.up), "no rows left behind: ↑ is the app's")

            let removed = world.codeField()
            removed.type("pri")
            world.config.codingLanguage = nil
            removed.host.send(.configChanged)
            #expect(removed.document == "pri" && removed.host.preedit.isEmpty && !removed.host.composer.coding, "\(removed)")
        }
    }

    @Test func secureInputPutsTheWordIn() async throws {
        try await inEnglish {
            let world = try Self.coding()
            let field = world.codeField()
            field.type("pri")
            field.host.secure = true
            #expect(!field.press(SuggestionKeys.key("n")) && !field.press(SuggestionKeys.key("t")))
            #expect(field.document == "print" && field.host.preedit.isEmpty, "\(field)")

            let anywhere = world.codeField()
            anywhere.type("pri")
            world.secureInputAnywhere = true
            #expect(!anywhere.press(SuggestionKeys.key("n")) && !anywhere.press(SuggestionKeys.key("t")))
            #expect(anywhere.document == "print" && anywhere.host.preedit.isEmpty, "\(anywhere)")
        }
    }

    @Test func whereRowsMayNotShowTheLettersGoStraightIn() async throws {
        try await inEnglish {
            let world = try Self.coding()
            let terminal = world.codeField(terminal: true)
            for letter in "pr" { #expect(!terminal.press(SuggestionKeys.key(letter)), "a terminal: \(letter)") }
            #expect(terminal.document == "pr" && terminal.host.preedit.isEmpty, "\(terminal)")

            let password = world.codeField(app: "com.apple.TextEdit")
            var context = password.host.context
            context.field = FieldInfo(app: "com.apple.TextEdit", terminal: false, secure: true)
            password.host.send(.key(SuggestionKeys.key("p"), context))
            #expect(password.host.preedit.isEmpty && !password.host.composer.isComposing, "a password field: \(password)")

            world.config.changeProfile(for: SuggestionsApps.weChat) { $0.startingInput = .code }
            let secure = world.field(app: SuggestionsApps.weChat, passwordField: true)
            #expect(secure.host.composer.input == .code)
            for letter in "pr" { #expect(!secure.press(SuggestionKeys.key(letter)), "secure input: \(letter)") }
            #expect(secure.document == "pr" && secure.host.preedit.isEmpty, "\(secure)")

            let remote = world.codeField(app: SuggestionsApps.remoteDesktop)
            for letter in "pr" { #expect(!remote.press(SuggestionKeys.key(letter)), "a remote desktop: \(letter)") }
            #expect(remote.document == "pr" && remote.host.preedit.isEmpty, "\(remote)")

            world.switches.apps[SuggestionsApps.editor] = false
            let off = world.codeField()
            for letter in "pr" { #expect(!off.press(SuggestionKeys.key(letter)), "Suggestions off: \(letter)") }
            #expect(off.document == "pr" && off.host.preedit.isEmpty, "\(off)")
        }
    }

    @Test func theLanguagesTypeAsBefore() async throws {
        try await inEnglish {
            let world = try Self.coding()
            let english = world.field()
            #expect(english.host.composer.input == .language(.english))
            for letter in "pr" { #expect(!english.press(SuggestionKeys.key(letter))) }
            #expect(english.document == "pr" && english.host.preedit.isEmpty, "\(english)")
        }
    }

    @Test func aComposerOnItsOwnHoldsNone() {
        let composer = Composer(engine: LatinEngine())
        composer.hasCode = true
        composer.setInput(.code)
        #expect(composer.coding)
        let p = KeyEvent(keyCode: 0x23, characters: "p")
        #expect(!composer.handleKeyDown(p).handled && composer.codeWord == nil && !composer.isComposing)
        composer.holdsCodeWord = { true }
        let held = composer.handleKeyDown(p)
        #expect(held == .consumed([.updateMarkedText]) && composer.codeWord == "p" && composer.markedText == "p")
        #expect(!composer.wantsPanel, "no panel of the composer's: the rows are the session's")
        #expect(composer.commitAll().contains(.commit("p")) && composer.codeWord == nil && !composer.isComposing)
    }
}

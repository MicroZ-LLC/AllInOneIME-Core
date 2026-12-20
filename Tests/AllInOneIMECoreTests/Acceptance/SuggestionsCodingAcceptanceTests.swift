import Foundation
import Testing
@testable import AllInOneIMECore
import AllInOneIMETestSupport

@Suite(.serialized, SuggestionsOneAtATime())
struct SuggestionsCodingAcceptanceTests {
    func inEnglish(_ body: () throws -> Void) async rethrows { try await withInterfaceLanguage("en", body) }

    static func pack(_ name: String) throws -> CodingLanguagePack {
        try JSONDecoder().decode(CodingLanguagePack.self, from: SuggestionsFixtures.data(name, in: "packs"))
    }

    static func coding(input: Language = .english, more: [CodingLanguagePack] = []) throws -> SuggestionsWorld {
        let world = SuggestionsWorld(input: input)
        world.addCode("python", packs: [try pack("python")] + more)
        return world
    }

    static func coding(_ pack: CodingLanguagePack) -> SuggestionsWorld {
        let world = SuggestionsWorld()
        world.addCode(pack.language, packs: [pack])
        return world
    }

    static func texts(_ field: SuggestionsField) -> [String] { field.rows.map { $0.text + " " + $0.comment } }

    static func said(_ field: SuggestionsField, since start: Int) -> [String] {
        field.host.outputs.dropFirst(start).compactMap { output in
            switch output {
            case let .notice(text): return text
            case let .panel(model?): return model.detail
            default: return nil
            }
        }
    }

    static func chooser(_ field: SuggestionsField) -> Bool { !field.rows.isEmpty }

    static func translateAsYouTypeOn(_ field: SuggestionsField) {
        _ = field.host.session.apply(field.host.composer.setTranslateMode(TranslateMode.Session(target: .chinese)))
    }

    static func beforeCaret(_ field: SuggestionsField, since: Int) -> String {
        let back = field.host.outputs.dropFirst(since).compactMap { output -> Int? in
            if case let .moveCaret(back, _) = output { return back } else { return nil }
        }.last ?? 0
        let text = field.document as NSString
        return text.substring(to: max(0, text.length - back))
    }

    static func withoutRanges(_ context: FieldContext) -> FieldContext {
        var context = context
        context.read.subtract([.selectedRange, .selection])
        context.selectedRange = nil
        context.selection = nil
        return context
    }

    static func tabWithoutRanges(after text: String, in field: SuggestionsField, until shown: () -> Bool) -> (String, [SessionOutput]) {
        for character in text {
            field.host.send(.key(SuggestionKeys.key(character), withoutRanges(field.host.context)))
            field.host.document.append(character)
            field.noteTimers()
        }
        let rows = field.settle(until: shown)
        #expect(rows, "\(texts(field))")
        let before = field.host.outputs.count
        field.host.send(.key(SuggestionKeys.tab, withoutRanges(field.host.context)))
        let outputs = Array(field.host.outputs.dropFirst(before))
        let put = outputs.compactMap { output -> String? in
            if case let .commit(text) = output { return text } else if case let .commitAfterKey(text) = output { return text }
            return nil
        }.joined()
        return (put, outputs)
    }

    @Test func aLongPressOfShiftTogglesTranslateAsYouTypeDirectly() async throws {
        try await inEnglish {
            let world = try Self.coding()
            let field = world.field()
            field.holdShift()
            #expect(world.translateAsYouType, "on at once")
            #expect(!Self.chooser(field), "no chooser: \(Self.texts(field))")
            field.holdShift()
            #expect(!world.translateAsYouType, "off again")
            #expect(!Self.chooser(field), "\(Self.texts(field))")
        }
    }

    @Test func aTapOfShiftGoesThroughTheInputs() async throws {
        try await inEnglish {
            let world = try Self.coding(input: .chinese)
            #expect(world.config.inputs == [.language(.chinese), .language(.english), .code], "\(world.config.inputs)")
            let field = world.field()
            #expect(field.host.composer.input == .language(.chinese))
            var seen: [Input] = []
            for _ in 0..<3 {
                let before = field.host.outputs.count
                field.tapShift()
                field.fireTimers()
                let input = field.host.composer.input
                seen.append(input)
                #expect(!Self.chooser(field), "\(input): \(Self.texts(field))")
                if input == .code {
                    #expect(Self.said(field, since: before).contains { $0.contains("Code") }, "\(Self.said(field, since: before))")
                    let start = field.document
                    field.type("pr")
                    #expect(field.host.composes("pr") && field.document == start, "held: \(field.host.composing)")
                    #expect(field.settle { field.shown(["print"]) == ["print"] }, "Code's rows: \(Self.texts(field))")
                    field.press(SuggestionKeys.space)
                }
            }
            #expect(seen == [.language(.english), .code, .language(.chinese)], "\(seen)")
            #expect(!world.translateAsYouType, "a tap toggles nothing")
            field.type("nihao")
            #expect(field.host.composes("nihao"), "pinyin again: \(field.host.composing)")
        }
    }

    @Test func inCodeTheLongPressSaysTranslateAsYouTypeIsntAvailable() async throws {
        try await inEnglish {
            let world = try Self.coding()
            let field = world.codeField()
            #expect(field.host.composer.input == .code)
            let before = field.host.outputs.count
            field.holdShift()
            let said = Self.said(field, since: before)
            #expect(said.contains { $0.contains("Translate as You Type") }, "it says so: \(said)")
            #expect(!world.translateAsYouType, "not on in Code")
            #expect(field.host.composer.input == .code && !Self.chooser(field), "\(Self.texts(field))")
            field.tapShift()
            #expect(field.host.composer.input != .code)
            field.holdShift()
            #expect(world.translateAsYouType, "in a language: on")
        }
    }

    @Test func noChooserEver() async throws {
        try await inEnglish {
            let world = try Self.coding(input: .chinese)
            let field = world.field()
            var inputs: [Input] = []
            for _ in 0..<3 {
                let input = field.host.composer.input
                inputs.append(input)
                field.holdShift()
                field.pause(5)
                #expect(!Self.chooser(field), "\(input): \(Self.texts(field))")
                if input != .language(.chinese) {
                    let start = field.document
                    #expect(!field.press(SuggestionKeys.digit(2)) && field.document == start + "2", "\(input): \(field.document)")
                    for key in [SuggestionKeys.down, SuggestionKeys.enter] {
                        #expect(!field.press(key), "\(input): the app's")
                    }
                    field.press(SuggestionKeys.space)
                }
                world.translateAsYouType = false
                field.tapShift()
            }
            #expect(inputs == [.language(.chinese), .language(.english), .code], "\(inputs)")
        }
    }

    @Test func aLongPressOfShiftDoesntSwitchTheInput() async throws {
        try await inEnglish {
            let world = try Self.coding(input: .chinese)
            let field = world.field()
            #expect(field.host.composer.input == .language(.chinese))
            field.holdShift()
            #expect(field.host.composer.input == .language(.chinese), "still pinyin")
            field.type("nihao")
            #expect(field.host.composes("nihao"), "\(field.host.composing)")

            let code = world.codeField(app: "com.apple.TextEdit")
            code.holdShift()
            #expect(code.host.composer.input == .code, "still Code")
            code.type("pr")
            #expect(code.host.composes("pr") && code.document.isEmpty, "Code holds its word (decision 33): \(code.host.composing)")
        }
    }

    @Test func shiftHeldWhileTypingTogglesNothing() async throws {
        try await inEnglish {
            let world = try Self.coding()
            for field in [world.field(), world.codeField(app: "com.apple.TextEdit")] {
                let input = field.host.composer.input
                let before = field.host.outputs.count
                field.host.modifiers(ModifierChange(key: .modifier(.shift, .left), modifiers: [.shift, .leftShift], timestamp: world.clock.timestamp))
                field.noteTimers()
                world.clock.advance(0.2)
                field.press(SuggestionKeys.key("H"))
                world.clock.advance(1.5)
                field.fireTimers()
                field.host.modifiers(ModifierChange(key: .modifier(.shift, .left), modifiers: [], timestamp: world.clock.timestamp))
                field.noteTimers()
                #expect(!world.translateAsYouType && !Self.chooser(field), "\(input): \(Self.texts(field))")
                #expect(!Self.said(field, since: before).contains { $0.contains("Translate as You Type") },
                        "\(input): \(Self.said(field, since: before))")
                #expect(field.host.composer.input == input)
            }
            let field = world.field(app: "com.apple.Notes")
            field.holdShift()
            #expect(world.translateAsYouType, "held on its own, it toggles")
        }
    }

    @Test func translateAsYouTypeNeverRunsInCode() async throws {
        try await inEnglish {
            let world = try Self.coding()
            let field = world.field()
            Self.translateAsYouTypeOn(field)
            for _ in 0..<3 {
                field.tapShift()
                guard field.host.composer.input == .code else { continue }
                #expect(field.host.composer.translateModeChip() == nil, "no chip in Code")
                let start = field.document
                field.type("pr")
                #expect(field.host.marked.isEmpty && field.document == start + "pr", "straight in: \(field.host.marked)")
                field.press(SuggestionKeys.space)
            }

            let code = world.codeField(app: "com.apple.TextEdit")
            Self.translateAsYouTypeOn(code)
            #expect(code.host.composer.input == .code && code.host.composer.translateModeChip() == nil)
            code.type("print")
            #expect(code.host.composes("print") && code.document.isEmpty, "nothing to translate: \(code.host.composing)")
        }
    }

    @Test func codeIsAFieldsInputNotAModeOfEveryField() async throws {
        try await inEnglish {
            let world = try Self.coding(input: .chinese)
            let first = world.field()
            first.tapShift()
            first.tapShift()
            #expect(first.host.composer.input == .code)
            for app in [SuggestionsApps.editor, "com.apple.TextEdit", SuggestionsApps.chrome] {
                let field = world.field(app: app)
                #expect(field.host.composer.input == .language(.chinese), "\(app): \(field.host.composer.input)")
                field.type("nihao")
                #expect(field.host.composes("nihao"), "\(app): pinyin (\(field.host.composing))")
            }
            first.tapShift()
            first.type("nihao")
            #expect(first.host.composes("nihao"), "pinyin after a tap of Shift (\(first.host.composing))")
        }
    }

    @Test func aTapOfShiftSkipsCodeUntilItsPackIsInstalled() async throws {
        try await inEnglish {
            let world = SuggestionsWorld()
            world.addCode("java", packs: [try Self.pack("python")])
            let field = world.field()
            var seen: [Input] = []
            for _ in 0..<4 {
                field.tapShift()
                seen.append(field.host.composer.input)
            }
            #expect(!seen.contains(.code), "no Java pack, no Code: \(seen)")
            #expect(Set(seen) == [.language(.chinese), .language(.english)], "\(seen)")

            world.packs.append(try Self.pack("java"))
            field.host.send(.configChanged)
            seen = []
            for _ in 0..<3 {
                field.tapShift()
                seen.append(field.host.composer.input)
            }
            #expect(seen.contains(.code), "its pack in: \(seen)")
            let other = world.field(app: "com.apple.TextEdit")
            other.tapShift()
            #expect(other.host.composer.input == .code, "English → Code: \(other.host.composer.input)")
        }
    }

    @Test func anAppMayStartInCode() async throws {
        try await inEnglish {
            let world = try Self.coding(input: .chinese)
            let mail = "com.apple.mail"
            world.config.changeProfile(for: mail) { $0.startingInput = .code }
            let json = String(decoding: try JSONEncoder().encode(world.config), as: UTF8.self)
            #expect(json.contains(#""inputLanguage":"code""#) && json.contains(#""codingLanguage":"python""#), "\(json)")
            let read = try JSONDecoder().decode(Config.self, from: Data(json.utf8))
            #expect(read.profile(for: mail)?.startingInput == .code && read.codingLanguage == "python")
            #expect(read.inputs == [.language(.chinese), .language(.english), .code], "\(read.inputs)")

            let field = world.field(app: mail)
            #expect(field.host.composer.input == .code, "\(field.host.composer.input)")
            field.type("pr")
            #expect(field.host.composes("pr") && field.document.isEmpty, "Code holds its word (decision 33): \(field.host.composing)")
            #expect(field.settle { field.shown(["print"]) == ["print"] }, "Code's rows: \(Self.texts(field))")
            field.press(SuggestionKeys.space)
            let notes = world.field(app: "com.apple.Notes")
            #expect(notes.host.composer.input == .language(.chinese))
            notes.type("nihao")
            #expect(notes.host.composes("nihao"), "\(notes.host.composing)")
            field.tapShift()
            #expect(field.host.composer.input == .language(.chinese), "Code → 中: \(field.host.composer.input)")

            let missing = SuggestionsWorld(input: .chinese)
            missing.addCode("java", packs: [try Self.pack("python")])
            missing.config.changeProfile(for: mail) { $0.startingInput = .code }
            #expect(missing.field(app: mail).host.composer.input == .language(.chinese), "no Java pack: the default input")
        }
    }

    @Test func changingCodesLanguageChangesItsRowsAtOnce() async throws {
        try await inEnglish {
            let world = try Self.coding(more: [try Self.pack("java")])
            let field = world.codeField()
            field.type("if")
            #expect(field.settle { Self.texts(field).contains { $0.contains("if block") } }, "Python's: \(Self.texts(field))")
            field.press(SuggestionKeys.space)
            world.config.codingLanguage = "java"
            field.host.send(.configChanged)
            #expect(field.host.composer.input == .code, "still Code")
            field.type("if")
            #expect(field.settle { Self.texts(field).contains { $0.contains("if statement") } }, "Java's: \(Self.texts(field))")
            #expect(!Self.texts(field).contains { $0.contains("if block") }, "\(Self.texts(field))")
            #expect(field.press(SuggestionKeys.tab))
            #expect(field.document == "if if () {\n    \n}", "\(field.document.debugDescription)")
        }
    }

    @Test func removingThePackOfCodesLanguageRemovesCode() async throws {
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent("code-removed-\(UUID().uuidString)", isDirectory: true)
        defer { try? FileManager.default.removeItem(at: folder) }
        let plugins = folder.appendingPathComponent("plugins", isDirectory: true)
        try FileManager.default.createDirectory(at: plugins, withIntermediateDirectories: true)
        let url = folder.appendingPathComponent("config.json")
        try Data(#"{"inputLanguages": ["zh", "en"], "codingLanguage": "python"}"#.utf8).write(to: url)
        let packs = CodingPackStore(directory: folder.appendingPathComponent("CodingPacks", isDirectory: true))
        _ = try packs.keep(SuggestionsFixtures.data("python", in: "packs"), language: "python")
        let service = SettingsService(store: SettingsStore(configURL: url), platform: .mac, library: PluginLibrary(directory: plugins),
                                      secrets: .inMemory(), codingLibrary: CodingPackLibrary(store: packs))
        #expect(try Config.load(from: url).inputs == [.language(.chinese), .language(.english), .code])
        let removed = await service.perform(SettingsAction(field: "code.installed", name: SettingsAction.remove, item: "python"))
        #expect((try? removed.get()) != nil, "\(removed)")
        #expect(packs.installed().isEmpty)
        let after = try Config.load(from: url)
        #expect(after.codingLanguage == nil && after.inputs == [.language(.chinese), .language(.english)], "\(after.inputs)")

        try await inEnglish {
            let world = try Self.coding()
            let field = world.codeField()
            #expect(field.host.composer.input == .code)
            world.packs = []
            world.config.codingLanguage = nil
            field.host.send(.configChanged)
            #expect(field.host.composer.input == .language(.english), "its default input: \(field.host.composer.input)")
            field.type("re")
            field.idle()
            #expect(!field.shown(["return"]).contains("return"), "\(Self.texts(field))")
            var seen: [Input] = []
            for _ in 0..<3 {
                field.tapShift()
                seen.append(field.host.composer.input)
            }
            #expect(!seen.contains(.code), "\(seen)")
        }
    }

    @Test func inCodeNoWordIsLearnedAsEnglish() async throws {
        try await inEnglish {
            let world = try Self.coding()
            world.englishDictionary = EnglishDictionary(["hello", "world"])
            for app in [SuggestionsApps.editor, "com.apple.TextEdit"] {
                let field = world.codeField(app: app)
                #expect(field.host.composer.input == .code)
                field.type("zorblax ok ")
                #expect(field.rows.isEmpty, "\(Self.texts(field))")
            }
            #expect(!world.learned.contains { EnglishWords.key($0) == "zorblax" }, "\(world.learned)")

            let english = try Self.coding()
            english.englishDictionary = EnglishDictionary(["hello", "world"])
            for app in [SuggestionsApps.editor, "com.apple.TextEdit"] {
                let prose = english.field(app: app)
                #expect(prose.host.composer.input == .language(.english))
                prose.type("zorblax ok ")
            }
            #expect(english.learned.map(EnglishWords.key) == ["zorblax"], "in English: learned (\(english.learned))")
        }
    }

    @Test func keywordsAreRowsFromTwoCharactersOn() async throws {
        try await inEnglish {
            let world = try Self.coding()
            let field = world.codeField()
            field.type("r")
            field.idle()
            #expect(!Self.texts(field).contains { $0.contains("return") }, "one character: none (\(Self.texts(field)))")
            field.type("e")
            #expect(field.settle { field.shown(["return", "raise"]).contains("return") }, "\(Self.texts(field))")
            #expect(!field.shown(["return", "raise"]).contains("raise"), "\(Self.texts(field))")
            field.type("turn")
            field.idle()
            #expect(!field.shown(["return"]).contains("return"), "typed exactly: not offered (\(Self.texts(field)))")
        }
    }

    @Test func onlyTheCodingLanguagesPackGivesRows() async throws {
        try await inEnglish {
            let world = try Self.coding(more: [try Self.pack("java"), try Self.pack("javascript")])
            let python = world.codeField()
            python.type("if")
            #expect(python.settle { Self.texts(python).contains { $0.contains("if block") } }, "\(Self.texts(python))")
            #expect(!Self.texts(python).contains { $0.contains("if statement") }, "not Java's: \(Self.texts(python))")
            var before = python.host.outputs.count
            #expect(python.press(SuggestionKeys.tab))
            #expect(python.document == "if :\n    ", "\(python.document.debugDescription)")
            #expect(Self.beforeCaret(python, since: before) == "if ", "\(Self.beforeCaret(python, since: before).debugDescription)")

            let other = world.codeField(app: "com.apple.TextEdit")
            other.type("fun")
            other.idle()
            #expect(!other.shown(["function"]).contains("function"), "JavaScript's: \(Self.texts(other))")

            world.config.codingLanguage = "java"
            let java = world.codeField(app: "com.apple.Notes")
            java.type("if")
            #expect(java.settle { Self.texts(java).contains { $0.contains("if statement") } }, "\(Self.texts(java))")
            #expect(!Self.texts(java).contains { $0.contains("if block") }, "not Python's: \(Self.texts(java))")
            before = java.host.outputs.count
            #expect(java.press(SuggestionKeys.tab))
            #expect(java.document == "if () {\n    \n}", "\(java.document.debugDescription)")
            #expect(Self.beforeCaret(java, since: before) == "if (", "\(Self.beforeCaret(java, since: before).debugDescription)")
        }
    }

    @Test func noCodingRowsOutsideCode() async throws {
        try await inEnglish {
            let world = try Self.coding()
            let field = world.field()
            #expect(field.host.composer.input == .language(.english))
            field.type("re")
            field.idle()
            #expect(!field.shown(["return"]).contains("return"), "\(Self.texts(field))")
            #expect(!field.press(SuggestionKeys.tab))
            field.press(SuggestionKeys.space)
            field.tapShift()
            #expect(field.host.composer.input == .code)
            field.type("re")
            #expect(field.settle { field.shown(["return"]).contains("return") }, "in Code: \(Self.texts(field))")
        }
    }

    @Test func returnPicksCodesRowsInEveryApp() async throws {
        try await inEnglish {
            let world = try Self.coding()
            let editor = world.codeField()
            editor.type("pr")
            #expect(editor.settle { editor.shown(["print"]) == ["print"] }, "\(Self.texts(editor))")
            #expect(editor.press(SuggestionKeys.enter), "taken at once")
            #expect(editor.document == "print()", "\(editor.document.debugDescription)")

            let vsCode = world.codeField(app: SuggestionsApps.vsCode)
            vsCode.type("pr")
            #expect(vsCode.settle { vsCode.shown(["print"]) == ["print"] }, "\(Self.texts(vsCode))")
            #expect(vsCode.press(SuggestionKeys.enter), "a code editor: taken")
            #expect(vsCode.document.hasPrefix("print"), "\(vsCode.document.debugDescription)")

            for (app, terminal, inserted) in [(SuggestionsApps.slack, false, "print()"), (SuggestionsApps.chrome, false, "print()"),
                                              ("com.apple.Terminal", true, "print")] {
                let field = world.codeField(app: app, terminal: terminal)
                field.type("pr")
                #expect(field.settle { field.shown(["print"]).first == "print" }, "\(app): \(Self.texts(field))")
                #expect(field.host.panel?.highlighted == 0, "\(app): the first row chosen")
                #expect(field.press(SuggestionKeys.enter), "\(app): taken")
                #expect(field.document == inserted, "\(app): \(field.document.debugDescription)")
            }
        }
    }

    @Test func aSnippetGoesInWithItsLineBreaksAndTheCaretAtItsFirstTabStop() async throws {
        try await inEnglish {
            let world = try Self.coding()
            let field = world.codeField()
            field.type("cl")
            #expect(field.settle { field.rows.contains { ($0.text + $0.comment).contains("class with __init__") } },
                    "\(Self.texts(field))")
            let index = try #require(field.rows.firstIndex { ($0.text + $0.comment).contains("class with __init__") })
            let before = field.host.outputs.count
            #expect(field.pick(at: index))
            #expect(field.document == "class :\n    def __init__(self):\n        \n", "\(field.document.debugDescription)")
            #expect(Self.beforeCaret(field, since: before) == "class ",
                    "the caret where `${1:Name}` was: \(Self.beforeCaret(field, since: before).debugDescription)")
        }
    }

    @Test func theCaretGoesToTheSnippetsDollarZero() async throws {
        try await inEnglish {
            let world = try Self.coding()
            let field = world.codeField()
            field.type("pr")
            #expect(field.settle { field.shown(["print"]) == ["print"] }, "\(Self.texts(field))")
            let before = field.host.outputs.count
            #expect(field.press(SuggestionKeys.tab))
            #expect(field.document == "print()", "\(field.document)")
            #expect(field.host.outputs.dropFirst(before).contains { if case .moveCaret(back: 1, after: _) = $0 { true } else { false } },
                    "\(field.host.outputs.dropFirst(before))")
        }
    }

    @Test func withoutRangesTheCaretStaysAtTheEnd() async throws {
        try await inEnglish {
            let world = try Self.coding()
            let field = world.codeField()
            field.type("pr")
            #expect(field.settle { field.shown(["print"]) == ["print"] }, "\(Self.texts(field))")
            var context = field.host.context
            context.read.subtract([.selectedRange, .selection])
            context.selectedRange = nil
            context.selection = nil
            let before = field.host.outputs.count
            field.host.send(.key(SuggestionKeys.tab, context))
            let outputs = Array(field.host.outputs.dropFirst(before))
            #expect(outputs.contains { if case .commit("print()") = $0 { true } else if case .commitAfterKey("print()") = $0 { true } else { false } },
                    "\(outputs)")
            #expect(!outputs.contains { if case let .moveCaret(back, _) = $0 { back > 0 } else { false } }, "\(outputs)")
        }
    }

    @Test func theSpecsDefSnippet() async throws {
        try await inEnglish {
            let world = try Self.coding()
            let field = world.codeField()
            field.type("de")
            #expect(field.settle { field.rows.contains { ($0.text + $0.comment).contains("function") } }, "\(Self.texts(field))")
            let index = try #require(field.rows.firstIndex { ($0.text + $0.comment).contains("function") })
            let before = field.host.outputs.count
            #expect(field.pick(at: index))
            #expect(field.document == "def ():\n    ", "\(field.document.debugDescription)")
            #expect(Self.beforeCaret(field, since: before) == "def ", "\(Self.beforeCaret(field, since: before).debugDescription)")
        }
    }

    @Test func whereDollarZeroComesFirstTheCaretGoesThereAndTheNumberedStopsKeepTheirText() async throws {
        try await inEnglish {
            let world = Self.coding(Self.blocksPack)
            let field = world.codeField()
            field.type("tr")
            #expect(field.settle { Self.texts(field).contains { $0.contains("try/except") } }, "\(Self.texts(field))")
            let index = try #require(field.rows.firstIndex { ($0.text + $0.comment).contains("try/except") })
            let before = field.host.outputs.count
            #expect(field.pick(at: index))
            #expect(field.document == "try:\n    \nexcept Exception:", "\(field.document.debugDescription)")
            #expect(Self.beforeCaret(field, since: before) == "try:\n    ",
                    "the caret in the try body: \(Self.beforeCaret(field, since: before).debugDescription)")
        }
    }

    @Test func theFirstStopsMirrorsAreLeftEmptyToo() async throws {
        try await inEnglish {
            let world = Self.coding(Self.sortPack)
            let field = world.codeField()
            field.type("so")
            #expect(field.settle { Self.texts(field).contains { $0.contains("sort a range") } }, "\(Self.texts(field))")
            let index = try #require(field.rows.firstIndex { ($0.text + $0.comment).contains("sort a range") })
            let before = field.host.outputs.count
            #expect(field.pick(at: index))
            #expect(field.document == "sort(.begin(), .end(), less);", "\(field.document.debugDescription)")
            #expect(Self.beforeCaret(field, since: before) == "sort(", "\(Self.beforeCaret(field, since: before).debugDescription)")
        }
    }

    @Test func withoutRangesEveryStopKeepsItsTextAndTheCaretStaysAtTheEnd() async throws {
        try await inEnglish {
            let world = try Self.coding()
            let field = world.codeField()
            let (def, defOutputs) = Self.tabWithoutRanges(after: "def", in: field) {
                field.rows.contains { ($0.text + $0.comment).contains("function") }
            }
            #expect(def == "def name():\n    ", "\(def.debugDescription)")
            #expect(!defOutputs.contains { if case let .moveCaret(back, _) = $0 { back > 0 } else { false } }, "\(defOutputs)")

            let sorting = Self.coding(Self.sortPack)
            let other = sorting.codeField()
            let (sort, sortOutputs) = Self.tabWithoutRanges(after: "sort", in: other) {
                other.rows.contains { ($0.text + $0.comment).contains("sort a range") }
            }
            #expect(sort == "sort(v.begin(), v.end(), less);", "\(sort.debugDescription)")
            #expect(!sortOutputs.contains { if case let .moveCaret(back, _) = $0 { back > 0 } else { false } }, "\(sortOutputs)")
        }
    }

    @Test func aSnippetsLaterLinesAreIndentedAsTheCaretsLine() async throws {
        try await inEnglish {
            let world = Self.coding(Self.blocksPack)
            let field = world.codeField()
            field.host.document = "def main():\n    "
            field.type("tr")
            #expect(field.settle { Self.texts(field).contains { $0.contains("try/except") } }, "\(Self.texts(field))")
            let index = try #require(field.rows.firstIndex { ($0.text + $0.comment).contains("try/except") })
            let before = field.host.outputs.count
            #expect(field.pick(at: index))
            #expect(field.document == "def main():\n    try:\n        \n    except Exception:", "\(field.document.debugDescription)")
            #expect(Self.beforeCaret(field, since: before) == "def main():\n    try:\n        ",
                    "the caret in the try body, indented: \(Self.beforeCaret(field, since: before).debugDescription)")

            let loop = world.codeField()
            loop.host.document = "for x in xs:\n\t"
            loop.type("wh")
            #expect(loop.settle { Self.texts(loop).contains { $0.contains("endless loop") } }, "\(Self.texts(loop))")
            let row = try #require(loop.rows.firstIndex { ($0.text + $0.comment).contains("endless loop") })
            let start = loop.host.outputs.count
            #expect(loop.pick(at: row))
            #expect(loop.document == "for x in xs:\n\twhile True:\n\t\t\n\t", "\(loop.document.debugDescription)")
            #expect(Self.beforeCaret(loop, since: start) == "for x in xs:\n\twhile True:\n\t\t",
                    "the caret where `${1:pass}` was, indented: \(Self.beforeCaret(loop, since: start).debugDescription)")
        }
    }

    @Test func aDigitIsTypedNotAPick() async throws {
        try await inEnglish {
            let world = try Self.coding()
            let field = world.codeField()
            field.type("pr")
            #expect(field.settle { field.shown(["print"]) == ["print"] }, "\(Self.texts(field))")
            field.press(SuggestionKeys.digit(1))
            #expect(field.host.composes("pr1") && field.document.isEmpty, "\(field.host.composing) \(field.document)")
        }
    }

    @Test func theWholeTriggerStillOffersTheSnippet() async throws {
        try await inEnglish {
            let world = try Self.coding()
            let field = world.codeField()
            field.type("def")
            #expect(field.settle { field.rows.contains { ($0.text + $0.comment).contains("function") } }, "\(Self.texts(field))")
            #expect(field.rows.count == 1, "the snippet only, not the keyword: \(Self.texts(field))")
            let before = field.host.outputs.count
            #expect(field.press(SuggestionKeys.tab))
            #expect(field.document == "def ():\n    ", "\(field.document.debugDescription)")
            #expect(Self.beforeCaret(field, since: before) == "def ", "\(Self.beforeCaret(field, since: before).debugDescription)")
        }
    }

    @Test func aSnippetWhoseBodyDoesntStartWithWhatWasTypedIsntOffered() async {
        await inEnglish {
            let world = Self.coding(CodingLanguagePack(language: "example", title: "Example", version: "1.0.0", keywords: [], snippets: [
                .init(trigger: "main", body: "if __name__ == \"__main__\":\n    $0", title: "main guard"),
                .init(trigger: "mainloop", body: "mainloop()$0", title: "the main loop"),
            ]))
            let field = world.codeField()
            field.type("ma")
            #expect(field.settle { Self.texts(field).contains { $0.contains("the main loop") } }, "\(Self.texts(field))")
            field.idle()
            #expect(!Self.texts(field).contains { $0.contains("main guard") }, "\(Self.texts(field))")
        }
    }

    func type(_ text: String, into field: SuggestionsField, before: String, after: String) {
        var typed = ""
        for character in text {
            let left = before + typed
            let previous: FieldContext.BeforeCaret = left.last.map { FieldContext.BeforeCaret.text(String($0)) } ?? .nothing
            let context = FieldContext(read: .all, selectedRange: left.utf16.count..<left.utf16.count, beforeCaret: previous,
                                       text: FieldText(before: left, after: after))
            field.host.send(.key(SuggestionKeys.key(character), context))
            typed.append(character)
        }
    }

    @Test func theFieldsOwnWordsAreRows() async {
        await inEnglish {
            let world = Self.coding(Self.emptyPack)
            let field = world.codeField()
            let before = "result = compute_average(items)\ncox = 1\n"
            let after = "\nprint(compute_total(a), compute_total(b), compute_total(c))\n"
            type("c", into: field, before: before, after: after)
            field.idle()
            #expect(field.shown(["compute_total", "compute_average"]).filter { $0 != "?" }.isEmpty, "one character: none")
            type("o", into: field, before: before + "c", after: after)
            let words = ["compute_total", "compute_average", "cox"]
            #expect(field.settle { field.shown(words).prefix(2) == ["compute_total", "compute_average"] },
                    "the most frequent first (after the caret too): \(Self.texts(field))")
            #expect(!field.shown(words).contains("cox"), "3 characters: not offered")
        }
    }

    @Test func amongWordsAsFrequentTheNearestFirst() async {
        await inEnglish {
            let world = Self.coding(Self.emptyPack)
            let field = world.codeField()
            type("ta", into: field, before: "table_far = 1\nother = 2\nstill = 3\ntable_near = 4\n", after: "")
            #expect(field.settle { field.shown(["table_near", "table_far"]) == ["table_near", "table_far"] }, "\(Self.texts(field))")
        }
    }

    @Test func aDotStartsANewToken() async {
        await inEnglish {
            let world = Self.coding(Self.emptyPack)
            let field = world.codeField()
            type("self.co", into: field, before: "count_items(x)\n", after: "")
            #expect(field.settle { field.shown(["count_items"]) == ["count_items"] }, "\(Self.texts(field))")
        }
    }

    static let emptyPack = CodingLanguagePack(language: "example", title: "Example", version: "1.0.0", keywords: [], snippets: [])

    static let blocksPack = CodingLanguagePack(language: "example", title: "Example", version: "1.0.0", keywords: [], snippets: [
        .init(trigger: "try", body: "try:\n    $0\nexcept ${1:Exception}:", title: "try/except"),
        .init(trigger: "while", body: "while True:\n\t${1:pass}\n$0", title: "endless loop"),
    ])

    static let sortPack = CodingLanguagePack(language: "example", title: "Example", version: "1.0.0", keywords: [], snippets: [
        .init(trigger: "sort", body: "sort(${1:v}.begin(), ${1:v}.end(), ${2:less});$0", title: "sort a range"),
    ])

    static let computePack = CodingLanguagePack(language: "example", title: "Example", version: "1.0.0",
                                                keywords: ["compute_total", "compute_average"],
                                                snippets: [.init(trigger: "compute_sum", body: "compute_sum($0)", title: "sum")])

    @Test(arguments: [("com.apple.Terminal", true), (SuggestionsApps.vsCode, false)])
    func inTerminalsAndCodeEditorsTabInsertsTheChosenRowASnippetAsItsTrigger(_ app: String, _ terminal: Bool) async {
        await inEnglish {
            let world = Self.coding(Self.computePack)
            let field = world.codeField(app: app, terminal: terminal)
            field.type("co")
            #expect(field.settle { field.shown(["compute_total", "compute_average", "compute_sum"]).filter { $0 != "?" }.count == 3 },
                    "\(app): \(Self.texts(field))")
            #expect(field.shown(["compute_total", "compute_average", "compute_sum"]).first == "compute_sum", "\(app): \(Self.texts(field))")
            #expect(field.host.panel?.highlighted == 0, "\(app): the first row chosen")
            #expect(field.press(SuggestionKeys.tab))
            #expect(field.document == "compute_sum", "\(app): its trigger, not expanded (\(field.document))")
            #expect(field.rows.isEmpty, "\(app): the rows go (\(Self.texts(field)))")
            #expect(!field.press(SuggestionKeys.tab), "\(app): no rows, its Tab")
            #expect(field.document == "compute_sum", "\(app): \(field.document)")
        }
    }

    @Test func whereTheFieldTellsNoTextOnlyPacksApply() async {
        await inEnglish {
            let world = Self.coding(Self.computePack)
            let field = world.codeField(app: "com.apple.Terminal", terminal: true)
            field.host.tellsNoText = true
            field.host.document = "compute_zebra = 1\n"
            for character in "co" {
                var context = field.host.context
                context.read.remove(.text)
                context.text = nil
                field.host.send(.key(SuggestionKeys.key(character), context))
                field.host.document.append(character)
            }
            let words = ["compute_total", "compute_average", "compute_sum", "compute_zebra"]
            #expect(field.settle { field.shown(words).filter { $0 != "?" }.count == 3 }, "\(Self.texts(field))")
            #expect(!field.shown(words).contains("compute_zebra"), "\(Self.texts(field))")
        }
    }
}

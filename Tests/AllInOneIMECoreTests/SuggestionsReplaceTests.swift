import Foundation
import Testing
@testable import AllInOneIMECore
import AllInOneIMETestSupport

@Suite(.serialized, SuggestionsOneAtATime())
struct SuggestionsReplaceTests {
    func inEnglish(_ body: () throws -> Void) async rethrows { try await withInterfaceLanguage("en", body) }

    static let link = "https://github.com/octo-org/octo-repo/issues/1234"

    static func issue(_ number: Int, _ title: String) -> CompletionItem {
        CompletionItem(match: "#\(number)", title: "#\(number) \(title)", arg: "#\(number)",
                       variables: ["url": "https://github.com/octo-org/octo-repo/issues/\(number)", "title": title])
    }

    static func world(insert: String) throws -> SuggestionsWorld {
        let world = SuggestionsWorld()
        try world.github(items: [Self.issue(1234, "Fix login"),
                                 CompletionItem(match: "#1299", title: "#1299 Dark mode", arg: "#1299", variables: ["title": "Dark mode"]),
                                 CompletionItem(match: "#1277", title: "Crash", arg: "Fixes #1277")],
                         manifest: SuggestionsPlugins.githubManifest(query: false, insert: insert))
        return world
    }

    static let markdown = #"{ "default": ["[{title}]({url})", "{arg}"], "terminal": "{match}" }"#

    static func edits(_ field: SuggestionsField, since from: Int) -> [String] {
        field.host.outputs.dropFirst(from).compactMap { output -> String? in
            switch output {
            case let .commit(text): return "+" + text
            case let .replace(text, range): return (range.map { "\($0)" } ?? "selection") + " " + text
            default: return nil
            }
        }
    }

    static func typeWithoutRanges(_ field: SuggestionsField, _ text: String) {
        for character in text { pressWithoutRanges(field, SuggestionKeys.key(character)) }
    }

    @discardableResult
    static func pressWithoutRanges(_ field: SuggestionsField, _ key: KeyEvent) -> Bool {
        var context = field.host.context
        context.read.subtract([.selectedRange, .selection])
        (context.selectedRange, context.selection) = (nil, nil)
        let handled = field.host.press(key, with: context)
        if !handled, let text = key.printableText, key.key == .character { field.host.document += text }
        field.noteTimers()
        return handled
    }

    @Test func aLinkTakesTheTokensPlace() async throws {
        try await inEnglish {
            let world = try Self.world(insert: Self.markdown)
            let field = world.field()
            field.host.document = "See "
            field.type("#12")
            #expect(field.settle { field.issuesShown.first == "#1234" }, "\(field.rows.map(\.text))")
            let before = field.host.outputs.count
            #expect(field.press(SuggestionKeys.tab))
            #expect(field.document == "See [Fix login](\(Self.link))", "\(field.document)")
            #expect(Self.edits(field, since: before) == ["4..<7 [Fix login](\(Self.link))"])
            #expect(field.rows.isEmpty, "the token ended with it")
        }
    }

    @Test func theListFallsThroughToATemplateThatFollowsTheToken() async throws {
        try await inEnglish {
            let world = try Self.world(insert: Self.markdown)
            let field = world.field()
            field.type("#129")
            #expect(field.settle { field.issuesShown == ["#1299"] }, "\(field.rows.map(\.text))")
            let before = field.host.outputs.count
            #expect(field.press(SuggestionKeys.enter))
            #expect(field.document == "#1299" && Self.edits(field, since: before) == ["+9"], "\(Self.edits(field, since: before))")
        }
    }

    @Test func thePrefixIsTakenOutWithTheRest() async throws {
        try await inEnglish {
            let world = try Self.world(insert: Self.markdown)
            let field = world.field()
            field.type("＃12")
            #expect(field.settle { field.issuesShown.first == "#1234" }, "\(field.rows.map(\.text))")
            #expect(field.press(SuggestionKeys.tab))
            #expect(field.document == "[Fix login](\(Self.link))", "\(field.document)")
        }
    }

    @Test func aClickedRowTakesTheTokensPlaceToo() async throws {
        try await inEnglish {
            let world = try Self.world(insert: Self.markdown)
            let field = world.field()
            field.host.document = "a "
            field.type("#123")
            #expect(field.settle { field.issuesShown == ["#1234"] }, "\(field.rows.map(\.text))")
            let before = field.host.outputs.count
            field.host.send(.pick(0))
            #expect(field.document == "a [Fix login](\(Self.link))", "\(field.document)")
            #expect(Self.edits(field, since: before) == ["2..<6 [Fix login](\(Self.link))"])

            let again = world.field()
            again.host.document = "b "
            again.type("#1234")
            again.press(SuggestionKeys.backspace)
            again.host.document.removeLast()
            #expect(again.settle { again.issuesShown == ["#1234"] }, "\(again.rows.map(\.text))")
            again.host.send(.pick(0))
            #expect(again.document == "b [Fix login](\(Self.link))", "\(again.document)")
        }
    }

    @Test func anArgThatDoesntStartWithTheMatchReplaces() async throws {
        try await inEnglish {
            let world = try Self.world(insert: #"{ "default": "{arg}", "terminal": "{match}" }"#)
            let field = world.field()
            field.type("#127")
            #expect(field.settle { field.issuesShown == ["#1277"] }, "\(field.rows.map(\.text))")
            #expect(field.press(SuggestionKeys.tab))
            #expect(field.document == "Fixes #1277", "\(field.document)")
        }
    }

    @Test func withoutRangesTheTemplateIsSkippedForTheNext() async throws {
        try await inEnglish {
            let world = try Self.world(insert: Self.markdown)
            let field = world.field()
            Self.typeWithoutRanges(field, "#12")
            #expect(field.settle { field.issuesShown.first == "#1234" }, "\(field.rows.map(\.text))")
            let before = field.host.outputs.count
            #expect(Self.pressWithoutRanges(field, SuggestionKeys.tab))
            #expect(field.document == "#1234" && Self.edits(field, since: before) == ["+34"], "\(Self.edits(field, since: before))")

            let only = try Self.world(insert: #"{ "default": "[{title}]({url})", "terminal": "{match}" }"#)
            let other = only.field()
            Self.typeWithoutRanges(other, "#12")
            other.idle()
            #expect(other.rows.isEmpty, "nothing of it can go in there: \(other.rows.map(\.text))")
            other.type("3")
            #expect(other.settle { other.issuesShown == ["#1234"] }, "a key that tells where the token is: \(other.rows.map(\.text))")
        }
    }

    @Test func aTerminalGetsTheNextTemplate() async throws {
        try await inEnglish {
            let world = try Self.world(insert: #"{ "default": "{arg}", "terminal": "{match}" }"#)
            world.switches.insert = .markdownLink
            let field = world.field(app: "com.apple.Terminal", terminal: true)
            field.type("#12")
            #expect(field.settle { field.issuesShown.first == "#1234" }, "\(field.rows.map(\.text))")
            let before = field.host.outputs.count
            #expect(field.press(SuggestionKeys.tab))
            #expect(field.document == "#1234" && Self.edits(field, since: before) == ["+34"], "\(Self.edits(field, since: before))")
        }
    }

    @Test func aKeyWithoutRangesPutsInTheNextTemplate() async throws {
        try await inEnglish {
            let world = try Self.world(insert: Self.markdown)
            let field = world.field()
            field.type("#12")
            #expect(field.settle { field.issuesShown.first == "#1234" }, "\(field.rows.map(\.text))")
            #expect(Self.pressWithoutRanges(field, SuggestionKeys.enter))
            #expect(field.document == "#1234", "\(field.document)")
        }
    }

    @Test func markdownLinkEverywhereAndPerApp() async throws {
        try await inEnglish {
            let world = try Self.world(insert: #"{ "default": ["{arg} {title}", "{arg}"], "terminal": "{match}" }"#)
            world.switches.appInserts = [SuggestionsApps.slack: .markdownLink]
            for (app, expected) in [(SuggestionsApps.slack, "[Fix login](\(Self.link))"), (SuggestionsApps.editor, "#1234 Fix login")] {
                let field = world.field(app: app)
                field.type("#1234")
                #expect(field.settle { field.issuesShown == ["#1234"] }, "\(app): \(field.rows.map(\.text))")
                #expect(field.press(SuggestionKeys.tab))
                #expect(field.document == expected, "\(app)")
            }
            world.switches.insert = .markdownLink
            let field = world.field(app: SuggestionsApps.editor)
            field.type("#1234")
            #expect(field.settle { field.issuesShown == ["#1234"] }, "\(field.rows.map(\.text))")
            #expect(field.press(SuggestionKeys.tab))
            #expect(field.document == "[Fix login](\(Self.link))")
        }
    }

    @Test func markdownLinkIsOfferedAfterWithTitleAndLink() async {
        #expect(SuggestionsInsert.offered == [.title, .titleAndLink, .markdownLink])
        #expect(AppInsertChoice.offered.last == .off && AppInsertChoice.offered.dropLast().last == .insert(.markdownLink))
        #expect(SuggestionsInsert.markdownLink.templates == ["[{title}]({url})", "{arg}"])
        #expect(SuggestionsInsert(rawValue: "markdownLink") == .markdownLink)
        await withInterfaceLanguage("en") { #expect(SuggestionsInsert.markdownLink.label == "Markdown link") }
        await withInterfaceLanguage("zh-Hans") { #expect(SuggestionsInsert.markdownLink.label == "Markdown 链接") }
    }

    @Test func aClickSinceTheTokenGivesTheRowsKeysToTheApp() async throws {
        try await inEnglish {
            let world = try Self.world(insert: Self.markdown)
            for key in [SuggestionKeys.tab, SuggestionKeys.enter, SuggestionKeys.down, SuggestionKeys.up, SuggestionKeys.right,
                        SuggestionKeys.escape] {
                world.pointerUsed = false
                let field = world.field()
                field.host.document = "Hello\nsee "
                field.type("#12")
                #expect(field.settle { field.issuesShown.first == "#1234" }, "\(key.key): \(field.rows.map(\.text))")
                world.pointerUsed = true
                field.host.selection = 5..<5
                let before = field.host.outputs.count
                #expect(!field.press(key), "\(key.key): the app's")
                #expect(Self.edits(field, since: before).isEmpty, "\(key.key): \(Self.edits(field, since: before))")
                #expect(field.document == "Hello\nsee #12" && field.rows.isEmpty, "\(key.key): \(field.document)")
            }
            world.pointerUsed = false
            let field = world.field()
            field.host.document = "Hello\nsee "
            field.type("#12")
            #expect(field.settle { field.issuesShown.first == "#1234" }, "\(field.rows.map(\.text))")
            world.pointerUsed = true
            #expect(!field.press(SuggestionKeys.tab))
            world.pointerUsed = false
            field.type(" #12")
            #expect(field.settle { field.issuesShown.first == "#1234" }, "\(field.rows.map(\.text))")
            #expect(field.press(SuggestionKeys.tab))
            #expect(field.document == "Hello\nsee #12 [Fix login](\(Self.link))", "\(field.document)")
        }
    }

    @Test func aCaretMovedUnseenTakesNoTokenOut() async throws {
        try await inEnglish {
            let world = try Self.world(insert: Self.markdown)
            let field = world.field()
            field.host.document = "Hello\nsee "
            field.type("#12")
            #expect(field.settle { field.issuesShown.first == "#1234" }, "\(field.rows.map(\.text))")
            field.host.selection = 5..<5
            let before = field.host.outputs.count
            #expect(field.press(SuggestionKeys.tab))
            #expect(Self.edits(field, since: before) == ["+34"], "\(Self.edits(field, since: before))")
            #expect(field.document == "Hello34\nsee #12", "nothing taken out: \(field.document)")
        }
    }

    @Test func aReplacementIsReadBackFirst() async throws {
        try await inEnglish {
            let world = try Self.world(insert: Self.markdown)
            let field = world.field()
            field.host.document = "See "
            field.type("#12")
            #expect(field.settle { field.issuesShown.first == "#1234" }, "\(field.rows.map(\.text))")
            let before = field.host.outputs.count
            #expect(field.press(SuggestionKeys.tab))
            let checks = field.host.outputs.dropFirst(before).compactMap { output -> ReplacementCheck? in
                if case let .checkNextReplace(check) = output { return check } else { return nil }
            }
            #expect(checks == [ReplacementCheck(expected: "#12", otherwise: "34")])
            #expect(field.host.replacementsChecked == 1 && field.document == "See [Fix login](\(Self.link))", "\(field.document)")
        }
    }

    @Test func aRowPutInByAKeySaysSoFirst() async throws {
        try await inEnglish {
            func said(_ outputs: ArraySlice<SessionOutput>) -> [SessionOutput] {
                outputs.filter { output in
                    switch output {
                    case .rowByKey, .checkNextReplace, .replace, .commit, .commitAfterKey, .typeOut: return true
                    default: return false
                    }
                }
            }
            let world = try Self.world(insert: Self.markdown)
            let keypadEnter = KeyEvent(keyCode: VirtualKey.keypadEnter, characters: "\u{3}")
            for key in [SuggestionKeys.tab, SuggestionKeys.enter, keypadEnter] {
                let field = world.field()
                field.type("#12")
                #expect(field.settle { field.issuesShown.first == "#1234" }, "\(field.rows.map(\.text))")
                let before = field.host.outputs.count
                #expect(field.press(key))
                #expect(said(field.host.outputs.dropFirst(before))
                        == [.rowByKey, .checkNextReplace(ReplacementCheck(expected: "#12", otherwise: "34")),
                            .replace("[Fix login](\(Self.link))", range: 0..<3)], "\(key.key)")
                #expect(field.document == "[Fix login](\(Self.link))", "\(key.key): \(field.document)")
            }
            let plain = world.field()
            plain.type("#129")
            #expect(plain.settle { plain.issuesShown == ["#1299"] }, "\(plain.rows.map(\.text))")
            var before = plain.host.outputs.count
            #expect(plain.press(SuggestionKeys.enter))
            #expect(said(plain.host.outputs.dropFirst(before)) == [.rowByKey, .commit("9")] && plain.document == "#1299")
            let whole = world.field()
            whole.type("#1299")
            #expect(whole.settle { whole.issuesShown == ["#1299"] }, "\(whole.rows.map(\.text))")
            before = whole.host.outputs.count
            #expect(whole.pick(at: 0))
            #expect(said(whole.host.outputs.dropFirst(before)) == [.rowByKey] && whole.document == "#1299",
                    "\(said(whole.host.outputs.dropFirst(before)))")
            let clicked = world.field()
            clicked.type("#12")
            #expect(clicked.settle { clicked.issuesShown.first == "#1234" }, "\(clicked.rows.map(\.text))")
            before = clicked.host.outputs.count
            clicked.host.send(.pick(0))
            #expect(said(clicked.host.outputs.dropFirst(before))
                    == [.checkNextReplace(ReplacementCheck(expected: "#12", otherwise: "34")), .replace("[Fix login](\(Self.link))", range: 0..<3)])
        }
    }

    @Test func aClickedRowWhereTheTextMovedTakesNothingOut() async throws {
        try await inEnglish {
            for (insert, expected) in [(Self.markdown, "Hi, a #1234"), (#"{ "default": "[{title}]({url})", "terminal": "{match}" }"#, "Hi, a #123")] {
                let world = try Self.world(insert: insert)
                let field = world.field()
                field.host.document = "a "
                field.type("#123")
                #expect(field.settle { field.issuesShown == ["#1234"] }, "\(field.rows.map(\.text))")
                field.host.document = "Hi, a #123"
                field.host.send(.pick(0))
                #expect(field.host.replacementsChecked == 1, "\(insert)")
                #expect(field.document == expected, "\(insert): \(field.document)")
            }
        }
    }

    @Test func aCheckReplacesOnlyWhatItExpects() {
        func run(_ check: ReplacementCheck, on start: String, range: Range<Int>) -> (String, Bool) {
            var text = start as NSString
            let replaced = check.apply("[Fix](u)", range: range,
                                       read: { range in
                                           range.upperBound <= text.length ? text.substring(with: NSRange(location: range.lowerBound, length: range.count)) : nil
                                       },
                                       replace: { new, range in
                                           text = text.replacingCharacters(in: NSRange(location: range.lowerBound, length: range.count), with: new) as NSString
                                       },
                                       insert: { text = text.appending($0) as NSString })
            return (text as String, replaced)
        }
        let check = ReplacementCheck(expected: "#12", otherwise: "34")
        #expect(run(check, on: "See #12", range: 4..<7) == ("See [Fix](u)", true))
        #expect(run(check, on: "Hello see #12", range: 2..<5) == ("Hello see #1234", false), "other text there")
        #expect(run(check, on: "See #12", range: 6..<9) == ("See #1234", false), "nothing read back")
        #expect(run(ReplacementCheck(expected: "#12", otherwise: ""), on: "Hello see #12", range: 2..<5) == ("Hello see #12", false))
    }

    @Test func theWordsRangeNeverEndsBeforeItStarts() async throws {
        try await inEnglish {
            let world = try Self.world(insert: Self.markdown)
            world.addCode("python", packs: [try SuggestionsCodingPacksTests.shipped("python")])
            let field = world.codeField()
            field.host.document = "x = "
            field.type("abc")
            #expect(field.host.composer.codeWord == "abc")
            let session = field.host.session!
            (session.suggesting.token, session.suggesting.selectedToken) = ("c", "c")
            (session.suggesting.selected, session.suggesting.ranges, session.suggesting.tokenStart) = (7..<7, true, nil)
            let row = SuggestionRow(text: "#1234", comment: "", insertion: "[Fix](u)", replaces: true, plainInsertion: "c",
                                    completion: "#1234", typed: "c", pick: nil, source: "GitHub")
            let outputs = session.collect { session.suggestionsInsert(row, key: nil) }
            let ranges = outputs.compactMap { output -> Range<Int>? in if case let .replace(_, range) = output { return range } else { return nil } }
            #expect(ranges == [6..<6], "\(outputs)")
        }
    }

    @Test func theSelectionIsReadOnlyWhereItMayMatter() async throws {
        try await inEnglish {
            let world = try Self.world(insert: Self.markdown)
            let field = world.field()
            func reads(_ key: KeyEvent, in field: SuggestionsField) -> Bool {
                field.host.context(wantedFor: key).read.contains(.selectedRange)
            }
            for key in [SuggestionKeys.space, SuggestionKeys.enter, SuggestionKeys.left, SuggestionKeys.commandV, SuggestionKeys.backspace] {
                #expect(!reads(key, in: field), "\(key.key) with no token")
            }
            for character in ["#", "a", "7", "＃"] as [Character] {
                #expect(reads(SuggestionKeys.key(character), in: field), "\(character)")
            }
            field.type("#1")
            for key in [SuggestionKeys.space, SuggestionKeys.enter, SuggestionKeys.left, SuggestionKeys.backspace] {
                #expect(reads(key, in: field), "\(key.key) while a token is typed")
            }
            field.type(" ")
            #expect(!reads(SuggestionKeys.enter, in: field), "the token over")
            let terminal = world.field(app: "com.apple.Terminal", terminal: true)
            #expect(!reads(SuggestionKeys.key("#"), in: terminal), "a terminal tells none")
        }
    }

    @Test func aReplacingRowsPut() {
        let row = SuggestionRow(text: "#1234", comment: "", insertion: "[Fix](u)", replaces: true, plainInsertion: "#1234",
                                completion: "#1234", typed: "#12", pick: nil, source: "GitHub")
        #expect(row.put(ranges: true).text == "[Fix](u)" && row.put(ranges: true).replacing)
        #expect(row.put(ranges: false).text == "34" && !row.put(ranges: false).replacing)
        var none = row
        none.plainInsertion = "#12"
        #expect(none.put(ranges: false).text == "" && !none.put(ranges: false).replacing)
        var follows = row
        (follows.replaces, follows.insertion, follows.plainInsertion) = (false, "#1234 Fix", nil)
        #expect(follows.put(ranges: true).text == "34 Fix" && !follows.put(ranges: true).replacing)
        #expect(follows.rest(ranges: false) == "34 Fix")
    }
}

extension SuggestionsReplaceTests {
    @Test func aTokenLongerThanTheTextBeforeTheCaretPutsNothingInAndSaysWhy() async throws {
        try await inEnglish {
            let world = SuggestionsWorld()
            try world.github(items: [Self.issue(1223, "Fix login")],
                             manifest: SuggestionsPlugins.githubManifest(query: false, insert: #"{ "default": "[{title}]({url})" }"#))
            let field = world.field()
            field.type("#12")
            field.host.press(SuggestionKeys.key("2"))
            #expect(field.settle { field.issuesShown == ["#1223"] }, "\(field.rows.map(\.text))")
            let heard = Locked<[String]>(initialState: [])
            let stop = CoreLog.listen { message in
                if message.hasPrefix("suggestions: a row") { heard.withLock { $0.append(message) } }
            }
            defer { stop() }
            let before = field.host.outputs.count
            #expect(field.press(SuggestionKeys.tab))
            #expect(field.document == "#12" && Self.edits(field, since: before).isEmpty, "\(field.document) \(Self.edits(field, since: before))")
            let said = heard.withLock { $0 }
            #expect(said.count == 1 && said.allSatisfy { $0.contains("longer than the text before the caret") }, "\(said)")
            #expect(field.rows.isEmpty, "the token ended")
        }
    }
}

extension SuggestionsReplaceTests {
    @Test func aPluginsTerminalTemplatesGoInInTerminalsAndCodeEditors() async throws {
        try await inEnglish {
            let own = #"{ "default": "[{title}]({url})", "terminal": ["{arg} {title}", "{arg}"] }"#
            for (app, terminal) in [("com.apple.Terminal", true), (SuggestionsApps.vsCode, false)] {
                let field = try Self.world(insert: own).field(app: app, terminal: terminal)
                field.type("#12")
                #expect(field.settle { field.issuesShown.first == "#1234" }, "\(app): \(field.rows.map(\.text))")
                #expect(field.press(SuggestionKeys.tab))
                #expect(field.document == "#1234 Fix login", "\(app): \(field.document)")

                let none = try Self.world(insert: #"{ "default": "{arg} {title}" }"#).field(app: app, terminal: terminal)
                none.type("#12")
                #expect(none.settle { none.issuesShown.first == "#1234" }, "\(app): \(none.rows.map(\.text))")
                #expect(none.press(SuggestionKeys.tab))
                #expect(none.document == "#1234", "\(app), no terminal templates: \(none.document)")

                let chosen = try Self.world(insert: own)
                chosen.switches.insert = .id
                let choice = chosen.field(app: app, terminal: terminal)
                choice.type("#12")
                #expect(choice.settle { choice.issuesShown.first == "#1234" }, "\(app): \(choice.rows.map(\.text))")
                #expect(choice.press(SuggestionKeys.tab))
                #expect(choice.document == "#1234", "\(app), ID only chosen: \(choice.document)")
            }
        }
    }

    @Test func theTerminalClassHasTheSourcesOwnTemplates() {
        func source(_ terminal: CompletionInsert.Templates?) -> CompletionSource {
            var source = CompletionSource(name: "issues", title: LocalizedText(en: "Issues"), prefix: "#")
            source.insert = CompletionInsert(default: .templates(["{arg} {title}"]), terminal: terminal)
            return source
        }
        #expect(PluginRows.templates(source(.templates(["{arg}"])), .codeEditor) == ["{arg}"])
        #expect(PluginRows.templates(source(nil), .codeEditor) == ["{match}"])
        #expect(PluginRows.templates(source(.off), .codeEditor) == nil)
        #expect(PluginRows.templates(source(.templates(["{arg}"])), .codeEditor, insert: .title) == ["{arg} {title}", "{arg}"])
    }
}


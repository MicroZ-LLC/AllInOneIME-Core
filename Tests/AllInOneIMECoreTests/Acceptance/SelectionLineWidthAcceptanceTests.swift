import AllInOneIMETestSupport
import Foundation
import Testing
@testable import AllInOneIMECore

struct SelectionLineWidthAcceptanceTests {
    typealias Rig = TagOnlyAnswerAcceptanceTests.Rig

    static let room = 48

    struct Text: Sendable, CustomTestStringConvertible {
        var name: String
        var repeated: String
        var testDescription: String { name }

        func first(_ count: Int) -> String {
            String(String(repeating: repeated, count: count / repeated.count + 1).prefix(count)).trimmingCharacters(in: .whitespaces)
        }
    }

    static let texts = [
        Text(name: "Chinese", repeated: "今天下午三点我们在会议室讨论下一个版本的计划，请大家提前准备。"),
        Text(name: "rare Chinese characters", repeated: "𠮷𠀀𪚥"),
        Text(name: "English", repeated: "The report looks good, but please move the second chart to the top of page 3. "),
        Text(name: "one long word", repeated: "abcdefghij"),
        Text(name: "Chinese and English", repeated: "请把 PR 合并到 main 分支，然后 run the tests 再发布 v0.7.9。"),
        Text(name: "Japanese", repeated: "明日の会議は午後３時からです。カタカナも、"),
        Text(name: "Korean", repeated: "내일 회의는 오후 세 시에 시작합니다. "),
        Text(name: "Zhuyin and Korean letters", repeated: "ㄅㄆㄇㄈㅋㅋㅎㅎ"),
        Text(name: "emoji", repeated: "🎉👍😀🚀"),
        Text(name: "emoji of several characters", repeated: "👨‍👩‍👧‍👦🇨🇳👍🏽🧑🏻‍💻"),
        Text(name: "emoji with a variation selector", repeated: "❤️☀️✌️☎️"),
        Text(name: "emoji in a sentence", repeated: "Great work 🎉 谢谢大家 👍 see you 明天！"),
    ]

    static let words = [
        "en": (before: "On the selection: “", one: "” (1 character)", other: "” (%@ characters)"),
        "zh-Hans": (before: "对选中的文字：“", one: "”（1 字）", other: "”（%@ 字）"),
    ]

    static func columns(_ text: some Sequence<Character>) -> Int { text.reduce(0) { $0 + ($1.isASCII || $1 == "↵" ? 1 : 2) } }

    static func line(_ selection: String, _ language: String) -> String? {
        let composer = Composer(engine: FakeEngine(), voiceEnabled: false)
        composer.commands = Command.builtins
        composer.readSelection = { Composer.Selection(text: selection) }
        _ = composer.handleKeyDown(FakeHost.at)
        return SessionText.selectionHeader(composer, language: language)
    }

    static func line(showing preview: String, of selection: String, _ language: String) throws -> String {
        let (before, one, other) = try #require(words[language]), count = selection.count
        return before + preview + (count == 1 ? one : other.replacingOccurrences(of: "%@", with: String(count)))
    }

    static func preview(_ selection: String, _ language: String) throws -> String {
        let line = try #require(line(selection, language)), empty = try Self.line(showing: "|", of: selection, language)
        let around = empty.split(separator: "|").map(String.init)
        try #require(around.count == 2 && line.hasPrefix(around[0]) && line.hasSuffix(around[1]),
                     "the words and the number of all \(selection.count) characters: \(line)")
        return String(line.dropFirst(around[0].count).dropLast(around[1].count))
    }

    static func wrong(_ shown: String, for whole: String, slack: Int = 0) -> String? {
        let all = Array(whole)
        guard columns(all) > room else { return shown == whole ? nil : "\(whole.debugDescription) fits, shown: \(shown.debugDescription)" }
        let kept = Array(shown.dropLast())
        guard shown.last == "…", all.starts(with: kept) else { return "not its beginning and an ellipsis: \(shown.debugDescription)" }
        guard columns(kept) <= room else { return "\(columns(kept)) columns: \(shown.debugDescription)" }
        let more = all.dropFirst(kept.count), next = more.prefix(while: \.isWhitespace).count + 1
        return columns(kept) + columns(more.prefix(next)) > room - slack ? nil : "only \(columns(kept)) columns: \(shown.debugDescription)"
    }

    @Test(arguments: texts, ["en", "zh-Hans"])
    func thePreviewHasAtMostFortyEightColumnsAndATextThatFitsIsWhole(_ text: Text, _ language: String) throws {
        let wrong = try (1...100).compactMap { count in
            let selection = text.first(count)
            return Self.wrong(try Self.preview(selection, language), for: selection)
        }
        #expect(wrong.isEmpty, "\(wrong.count) of 100 lengths, first \(wrong.first ?? ""), last \(wrong.last ?? "")")
    }

    @Test(arguments: [
        (String(repeating: "字", count: 24), ""), (String(repeating: "字", count: 24), "字"),
        (String(repeating: "a", count: 48), ""), (String(repeating: "a", count: 48), "a"),
        (String(repeating: "é", count: 48), ""), (String(repeating: "я", count: 48), "я"),
        (String(repeating: "🎉", count: 24), ""), (String(repeating: "🎉", count: 24), "🎉"),
        ("a" + String(repeating: "字", count: 23), "字"), (String(repeating: "字", count: 23) + "ab", "c"),
        (String(repeating: "字", count: 23) + "ab", ""), (String(repeating: "a", count: 46) + "字", "a"),
        (String(repeating: "a", count: 47), "字"), (String(repeating: "a", count: 47), "🎉🎉"),
    ])
    func atTheLimitOneCharacterMoreTakesTheEllipsis(_ kept: String, _ more: String) throws {
        for language in ["en", "zh-Hans"] {
            #expect(try Self.preview(kept + more, language) == kept + (more.isEmpty ? "" : "…"))
        }
    }

    @Test(arguments: ["en", "zh-Hans"])
    func lineBreaksShowAsAMarkInTheSameRoom(_ language: String) throws {
        #expect(try Self.preview("one\ntwo\n\nthree", language) == "one ↵ two ↵ three")
        #expect(try Self.preview("第一行\r\n第二行", language) == "第一行 ↵ 第二行")
        for lineBreak in ["\n", "\r\n", "\n\n"] {
            for text in ["第一行", "the first line", "a"] {
                for count in [2, 5, 9, 40] {
                    let lines = Array(repeating: text, count: count), shown = try Self.preview(lines.joined(separator: lineBreak), language)
                    let wrong = Self.wrong(shown, for: lines.joined(separator: " ↵ "), slack: 3)
                    #expect(wrong == nil && !shown.contains(where: \.isNewline), "\(count) lines of \(text): \(wrong ?? shown)")
                }
            }
        }
    }

    @Test(arguments: ["en", "zh-Hans"])
    func theNumberInBracketsCountsTheWholeSelection(_ language: String) throws {
        let long = String(repeating: "字", count: Composer.maxSelectionLength)
        #expect(try Self.line(long, language) == Self.line(showing: String(repeating: "字", count: 24) + "…", of: long, language))
        let lines = String(repeating: "a long line of text\n", count: 100)
        #expect(try Self.line(lines, language) == Self.line(showing: "a long line of text ↵ a long line of text ↵ a lo…", of: lines, language))
    }

    @Test(arguments: ["en", "zh-Hans", "zh-Hant", "ja", "ko", "de", "fr", "es", "pt-BR"])
    func inEveryInterfaceLanguageThePreviewIsTheSame(_ language: String) throws {
        let line = try #require(Self.line(String(repeating: "字", count: 175), language))
        #expect(line.contains(String(repeating: "字", count: 24) + "…") && !line.contains(String(repeating: "字", count: 25)), "\(line)")
        #expect(line.contains("175"), "\(line)")
    }

    static let fit = ["字": 24, "a": 48, "🎉": 24]

    @Test(arguments: ["字", "a", "🎉"], ["en", "zh-Hans"])
    func thePanelShowsThatLineFromTheMagicKeyOnAndInACommand(_ letter: String, _ language: String) throws {
        let rig = Rig(.onDevice) { $0.uiLanguage = language }, selected = String(repeating: letter, count: 200)
        rig.host.document = selected
        rig.host.selection = 0..<(selected as NSString).length
        let fit = try #require(Self.fit[letter])
        let line = try Self.line(showing: String(repeating: letter, count: fit) + "…", of: selected, language)
        rig.host.press(FakeHost.at)
        #expect(rig.host.panel?.header == [line], "the key alone")
        rig.host.type("improve")
        #expect(rig.host.panel?.header == [line], "a name")
        rig.host.press(FakeHost.tab)
        try #require(rig.host.composer.draftCommand?.name == "improve")
        #expect(rig.host.panel?.header == [line], "in the command")
    }

    static func snippetHint(_ text: String) -> String {
        let composer = Composer(engine: FakeEngine(), voiceEnabled: false)
        composer.commands = Command.catalog([CustomCommand(name: "sig", type: .snippet, text: text)])
        composer.setInputMode(.english)
        _ = composer.handleKeyDown(FakeHost.at)
        for letter in "sig" { _ = composer.handleKeyDown(KeyEvent(keyCode: 0, characters: String(letter))) }
        _ = composer.handleKeyDown(FakeHost.tab)
        return SessionText.draftHint(composer, config: .default, language: "en")
    }

    static func replacement(_ phrase: String) -> String? {
        let engine = TextReplacementsEngine(base: EnglishWordsEngine(base: FakeEngine(), dictionary: EnglishDictionary([]))) { ["wo": phrase] }
        for key in "wo".unicodeScalars { _ = engine.processKey(Int32(key.value), mask: 0) }
        return engine.snapshot().candidates.map(\.text).first { !["我", "窝"].contains($0) }
    }

    @Test(arguments: ["字", "a", "🎉"])
    func thePreviewsOfASnippetAndOfATextReplacementStillCountCharacters(_ letter: String) {
        func text(_ count: Int) -> String { String(repeating: letter, count: count) }
        let snippets = [80, 81, 300].map { Self.snippetHint(text($0)) }
        #expect(snippets[0].hasSuffix("→ “\(text(80))”") && snippets[1].hasSuffix("→ “\(text(80))…”") && snippets[2] == snippets[1],
                "\(snippets)")
        let replacements = [60, 61, 300].map { Self.replacement(text($0)) }
        #expect(replacements == [text(60), text(60) + "…", text(60) + "…"], "\(replacements)")
    }
}

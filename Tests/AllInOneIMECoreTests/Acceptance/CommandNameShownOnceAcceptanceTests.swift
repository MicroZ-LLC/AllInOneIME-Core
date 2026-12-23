import AllInOneIMETestSupport
import Foundation
import Testing
@testable import AllInOneIMECore

@Suite(.serialized, SuggestionsOneAtATime())
struct CommandNameShownOnceAcceptanceTests {
    typealias Chord = MagicChordAcceptanceTests

    static let characters = ["@", "~", "#"]
    static let stored = ["~", "@"]
    static let languages = ["en", "zh", "zh-Hant", "de", "es", "fr", "ja", "ko", "pt-BR"]
    static let sentence = "summarize this"
    static let message = "Can we move the call?"
    static let slack = "com.tinyspeck.slackmacgap"

    static let own = [
        CustomCommand(name: "standup", type: .prompt, summary: "Standup", prompt: "Write my standup."),
        CustomCommand(name: "recap", type: .prompt, summary: "", prompt: "Write a recap."),
        CustomCommand(name: "weekly", type: .prompt, summary: "My weekly report", prompt: "Write my weekly report."),
    ]

    static let call = ReminderDraft(title: "call", due: DateComponents(year: 2027, month: 1, day: 15, hour: 17, minute: 0), hasTime: true)

    struct Row: Equatable, CustomStringConvertible {
        var title: String
        var name: String
        var description: String { "[\(title)] [\(name)]" }
    }

    static func opened(_ trigger: String, chord: KeyShortcut?, typing text: String = "", selecting selection: String? = nil,
                       in app: String? = nil, language: String = "en", adjust: (inout Config) -> Void = { _ in }) -> FakeHost {
        let host = Chord.host(trigger: trigger, chord: chord) {
            $0.uiLanguage = language
            adjust(&$0)
        }
        var usage = CommandUsage()
        for command in own { usage.record(command.name) }
        host.session.services.loadCommandUsage = { [usage] in usage }
        host.session.services.parseReminder = { $0.hasPrefix("remind") ? Self.call : ReminderDraft(title: $0) }
        if let app {
            host.app = app
            host.focus()
        }
        if let selection {
            host.readsWhatIsWanted = true
            host.document = selection
            host.selection = 0..<(selection as NSString).length
        }
        host.press(chord == nil ? TriggerPunctuationAcceptanceTests.key(trigger) : Chord.chordKey)
        host.type(text)
        return host
    }

    static func rows(_ host: FakeHost) -> [Row] { (host.panel?.rows ?? []).map { Row(title: $0.text, name: $0.comment) } }

    static func rewrites(_ trigger: String, chord: KeyShortcut?, language: String = "en", adjust: (inout Config) -> Void = { _ in }) -> [[Row]] {
        [rows(opened(trigger, chord: chord, typing: sentence, language: language, adjust: adjust)),
         rows(opened(trigger, chord: chord, selecting: message, language: language, adjust: adjust))]
    }

    @Test(arguments: stored)
    func aRewriteSaysImproveOnceWithACombination(_ trigger: String) async {
        await Chord.inEnglish {
            for rows in Self.rewrites(trigger, chord: Chord.chord) {
                #expect(rows.filter { $0.title == "Improve" } == [Row(title: "Improve", name: "")], "\(rows)")
                #expect(!rows.contains { $0.name.lowercased().contains("improve") }, "\(rows)")
            }
        }
    }

    @Test(arguments: characters)
    func aRewriteSaysImproveAndItsNameWithACharacter(_ trigger: String) async {
        await Chord.inEnglish {
            for rows in Self.rewrites(trigger, chord: nil) {
                #expect(rows.filter { $0.title == "Improve" } == [Row(title: "Improve", name: trigger + "improve")], "\(rows)")
            }
        }
    }

    @Test(arguments: stored)
    func aRewriteKeepsItsNameInChinese(_ trigger: String) async {
        await withInterfaceLanguage("zh") {
            for rows in Self.rewrites(trigger, chord: Chord.chord, language: "zh") {
                #expect(rows.filter { $0.title == "润色" } == [Row(title: "润色", name: "improve")], "\(rows)")
            }
            for rows in Self.rewrites(trigger, chord: nil, language: "zh") {
                #expect(rows.filter { $0.title == "润色" } == [Row(title: "润色", name: trigger + "improve")], "\(rows)")
            }
        }
    }

    @Test(arguments: stored)
    func aRowWithAnotherTitleKeepsItsName(_ trigger: String) async {
        await Chord.inEnglish {
            for (chord, prefix) in [(Chord.chord, ""), (nil, trigger)] as [(KeyShortcut?, String)] {
                let sentence = Self.rows(Self.opened(trigger, chord: chord, typing: Self.sentence) { $0.setOrder([OutputLanguage("ja")]) })
                #expect(sentence.contains(Row(title: "Translate into Japanese", name: prefix + "translate")), "\(sentence)")
                #expect(sentence.contains { $0.title == "Ask AI" && $0.name.hasSuffix(prefix + "question") }, "\(sentence)")
                let selected = Self.rows(Self.opened(trigger, chord: chord, typing: "make it shorter", selecting: Self.message))
                #expect(selected.contains(Row(title: "Rewrite the selection as it says", name: prefix + "improve")), "\(selected)")
                let reminder = Self.rows(Self.opened(trigger, chord: chord, typing: "remind me to call"))
                #expect(reminder.contains { $0.title.hasPrefix("Reminder: ") && $0.name == prefix + "reminder" }, "\(reminder)")
                let page = Self.rows(Self.opened(trigger, chord: chord, typing: "github.com"))
                #expect(page.contains { $0.title.hasPrefix("Open ") && $0.name.hasSuffix(" · " + prefix + "open") }, "\(page)")
            }
        }
    }

    @Test(arguments: stored)
    func aTranslationWithNoLanguageToNameSaysItOnce(_ trigger: String) async {
        await Chord.inEnglish {
            for (chord, name) in [(Chord.chord, ""), (nil, trigger + "translate")] as [(KeyShortcut?, String)] {
                let rows = Self.rows(Self.opened(trigger, chord: chord, typing: Self.sentence) { $0.setOrder([OutputLanguage("en")]) })
                #expect(rows.filter { $0.title.hasPrefix("Translate") } == [Row(title: "Translate", name: name)], "\(rows)")
            }
        }
    }

    static func reply(_ trigger: String, chord: KeyShortcut?, language: String) -> [Row] {
        rows(opened(trigger, chord: chord, selecting: message, in: slack, language: language))
    }

    @Test(arguments: stored)
    func aReplySaysReplyOnceWithACombination(_ trigger: String) async {
        await Chord.inEnglish {
            let rows = Self.reply(trigger, chord: Chord.chord, language: "en")
            #expect(rows.filter { $0.title == "Reply" } == [Row(title: "Reply", name: "")], "\(rows)")
            let character = Self.reply(trigger, chord: nil, language: "en")
            #expect(character.filter { $0.title == "Reply" } == [Row(title: "Reply", name: trigger + "reply")], "\(character)")
        }
        await withInterfaceLanguage("zh") {
            let rows = Self.reply(trigger, chord: Chord.chord, language: "zh")
            #expect(rows.filter { $0.title == "回复" } == [Row(title: "回复", name: "reply")], "\(rows)")
        }
    }

    @Test(arguments: stored)
    func aCommandOfTheUsersOwnIsNamedOnce(_ trigger: String) async {
        await Chord.inEnglish {
            let chord = Self.rows(Self.opened(trigger, chord: Chord.chord, typing: Self.sentence) { $0.customCommands = Self.own })
            for row in [Row(title: "Standup", name: ""), Row(title: "recap", name: ""), Row(title: "My weekly report", name: "weekly")] {
                #expect(chord.filter { $0.title == row.title } == [row], "\(chord)")
            }
            let character = Self.rows(Self.opened(trigger, chord: nil, typing: Self.sentence) { $0.customCommands = Self.own })
            for (title, name) in [("Standup", "standup"), ("recap", "recap"), ("My weekly report", "weekly")] {
                #expect(character.filter { $0.title == title } == [Row(title: title, name: trigger + name)], "\(character)")
            }
        }
    }

    @Test(arguments: stored)
    func aRenamedRewriteIsComparedByItsNewName(_ trigger: String) async {
        await Chord.inEnglish {
            for (summary, title, name) in [("Polish", "Polish", ""), (nil, "Improve", "polish")] as [(String?, String, String)] {
                let renamed = PresetOverride(name: "polish", summary: summary)
                for rows in Self.rewrites(trigger, chord: Chord.chord, adjust: { $0.presetCommands = ["improve": renamed] }) {
                    #expect(rows.filter { $0.title == title } == [Row(title: title, name: name)], "\(rows)")
                }
                for rows in Self.rewrites(trigger, chord: nil, adjust: { $0.presetCommands = ["improve": renamed] }) {
                    #expect(rows.filter { $0.title == title } == [Row(title: title, name: trigger + "polish")], "\(rows)")
                }
            }
        }
    }

    @Test(arguments: languages)
    func everyRowThatWritesSaysTheNameOnce(_ language: String) async {
        await withInterfaceLanguage(language) {
            for (text, selection) in [(Self.sentence, nil), ("", Self.message), ("", "这家店的菜很好吃")] as [(String, String?)] {
                let host = Self.opened("~", chord: Chord.chord, typing: text, selecting: selection, in: Self.slack, language: language) {
                    $0.customCommands = Self.own
                }
                let writes = zip(host.composer.oneAtVisible, Self.rows(host)).compactMap { action, row -> (name: String, row: Row)? in
                    guard case let .write(command) = action, command != .question else { return nil }
                    return (command.name, row)
                }
                #expect(writes.count >= 5, "\(Self.rows(host))")
                for (name, row) in writes { #expect(row.name == (row.title.lowercased() == name ? "" : name), "\(row)") }
            }
        }
    }
}

import AllInOneIMETestSupport
import Foundation
import Testing
@testable import AllInOneIMECore

struct MagicChordPlatformNamesTests {
    struct Pressed: Sendable, CustomTestStringConvertible {
        let chord: KeyShortcut
        let heldOnWindows: [Key.ModifierKind]
        let key: String

        var testDescription: String { chord.name }

        func onWindows(key: String) -> String {
            (heldOnWindows.map { PlatformTerms.windows.name($0) } + [key]).joined(separator: "+")
        }
    }

    static let languages = InterfaceLanguage.builtIn + StringCatalogCheck.languages
    static let macSymbols = "⌘⌥⌃⇧␣⏎⌤⌫⌦⇥⎋↖↘⇞⇟"

    static func pressed(_ keyCode: UInt16, _ modifiers: Modifiers, _ name: String, _ held: [Key.ModifierKind], _ key: String) -> Pressed {
        Pressed(chord: KeyShortcut(keyCode: keyCode, modifiers: modifiers, name: name), heldOnWindows: held, key: key)
    }

    static let chords = [
        Pressed(chord: MagicChord.recommended, heldOnWindows: [.option], key: "Space"),
        pressed(0x60, .shift, "⇧F5", [.shift], "F5"),
        pressed(0x26, .command, "⌘J", [ModifierRoles.windows.primary], "J"),
        pressed(0x32, .control, "⌃`", [.command], "`"),
        pressed(0x61, [.option, .shift], "⌥⇧F6", [.option, .shift], "F6"),
    ]

    static let editing = [
        pressed(VirtualKey.returnKey, .option, "⌥⏎", [.option], "Enter"),
        pressed(VirtualKey.keypadEnter, .option, "⌥⌤", [.option], "Enter"),
        pressed(VirtualKey.delete, .option, "⌥⌫", [.option], "Backspace"),
        pressed(VirtualKey.forwardDelete, .command, "⌘⌦", [ModifierRoles.windows.primary], "Delete"),
        pressed(VirtualKey.tab, .option, "⌥⇥", [.option], "Tab"),
        pressed(VirtualKey.home, .option, "⌥↖", [.option], "Home"),
        pressed(VirtualKey.end, .option, "⌥↘", [.option], "End"),
        pressed(VirtualKey.pageUp, .shift, "⇧⇞", [.shift], "Page Up"),
        pressed(VirtualKey.pageDown, .shift, "⇧⇟", [.shift], "Page Down"),
        pressed(VirtualKey.left, .option, "⌥←", [.option], "←"),
        pressed(VirtualKey.right, .option, "⌥→", [.option], "→"),
        pressed(VirtualKey.up, .option, "⌥↑", [.option], "↑"),
        pressed(VirtualKey.down, .option, "⌥↓", [.option], "↓"),
    ]

    static let refused = editing + [pressed(VirtualKey.escape, .command, "⌘⎋", [ModifierRoles.windows.primary], "Esc")]

    static func with<T>(_ terms: PlatformTerms, _ body: () -> T) -> T {
        var platform = Platform.current
        platform.terms = terms
        return Platform.$override.withValue(platform, operation: body)
    }

    static func names(_ chord: KeyShortcut, _ terms: PlatformTerms, in language: String = "en") -> [String] {
        with(terms) { [MagicChord.name(chord, language: language), MagicChord.spokenName(chord, language: language)] }
    }

    static func text(_ english: String, _ simplifiedChinese: String, in language: String) -> String? {
        switch language {
        case "en": return english
        case "zh-Hans": return simplifiedChinese
        default:
            CatalogLookupForTests.serve([english], in: [language])
            return CatalogLookupForTests.tables[language]?[english]
        }
    }

    @Test(arguments: chords + refused)
    func onWindowsAChordIsNamedByTheKeysThatPressIt(pressed: Pressed) {
        let held = Modifiers(pressed.heldOnWindows.map { Modifiers.kind($0) })
        let event = KeyEvent(keyCode: pressed.chord.keyCode, characters: "", modifiers: held)
        #expect(pressed.chord.matches(event, roles: PlatformTerms.windows.roles))
        let name = pressed.onWindows(key: pressed.key)
        #expect(Self.names(pressed.chord, .windows) == [name, name])
    }

    @Test func onWindowsAChordReadsAsWindowsWritesIt() {
        let expected = ["⌥Space": "Alt+Space", "⇧F5": "Shift+F5", "⌘J": "Ctrl+J", "⌥⏎": "Alt+Enter", "⌥⌫": "Alt+Backspace",
                        "⌥⇥": "Alt+Tab", "⌘⎋": "Ctrl+Esc", "⌥←": "Alt+←"]
        let named = (Self.chords + Self.refused).filter { expected[$0.chord.name] != nil }
            .map { ($0.chord.name, MagicChordPlatformNamesTests.names($0.chord, .windows)[0]) }
        #expect(Dictionary(uniqueKeysWithValues: named) == expected)
    }

    @Test(arguments: languages, chords + refused)
    func onWindowsEveryLanguageNamesTheKeysInWords(language: String, pressed: Pressed) throws {
        let key = try #require(pressed.key == "Space" ? Self.text("Space", "空格", in: language) : pressed.key)
        let name = pressed.onWindows(key: key), names = Self.names(pressed.chord, .windows, in: language)
        #expect(names == [name, name])
        #expect(!names.joined().contains { Self.macSymbols.contains($0) })
    }

    @Test(arguments: languages, editing)
    func onWindowsTheReasonAChordIsRefusedNamesItInWords(language: String, pressed: Pressed) throws {
        let sentence = try #require(Self.text("%@ is an editing key in text fields.", "%@ 是文本框的编辑键。", in: language))
        let problem = try #require(MagicChord.problem(pressed.chord, actionKey: nil))
        let message = Self.with(.windows) { problem.message(pressed.chord, language: language) }
        #expect(message == InterfaceText.fill(sentence, [pressed.onWindows(key: pressed.key)]))
    }

    @Test(arguments: chords + refused)
    func onAMacAChordKeepsItsSymbols(pressed: Pressed) {
        let spoken = pressed.chord.name
        #expect(Self.names(pressed.chord, .mac) == [spoken.replacingOccurrences(of: "Space", with: "␣"), spoken])
    }
}

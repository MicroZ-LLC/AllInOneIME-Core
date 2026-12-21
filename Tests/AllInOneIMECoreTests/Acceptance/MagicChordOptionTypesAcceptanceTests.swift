import Foundation
import Testing
@testable import AllInOneIMECore

struct MagicChordOptionTypesAcceptanceTests {
    static let english = "⌥ with a letter, digit or symbol types characters (for example accents)."
    static let chinese = "⌥ 加字母、数字或符号会打出字符（例如重音符号）。"

    static func shortcut(_ keyCode: UInt16, _ modifiers: Modifiers, _ name: String) -> KeyShortcut {
        KeyShortcut(keyCode: keyCode, modifiers: modifiers, name: name)
    }

    static let typingKeys: [KeyShortcut] = [
        shortcut(0x0E, .option, "⌥E"),
        shortcut(0x26, .option, "⌥J"),
        shortcut(0x00, .option, "⌥A"),
        shortcut(0x01, .option, "⌥S"),
        shortcut(0x20, .option, "⌥U"),
        shortcut(0x2D, .option, "⌥N"),
        shortcut(0x22, .option, "⌥I"),
        shortcut(0x32, .option, "⌥`"),
        shortcut(0x2C, .option, "⌥/"),
        shortcut(0x29, .option, "⌥;"),
        shortcut(0x1B, .option, "⌥-"),
        shortcut(0x18, .option, "⌥="),
        shortcut(0x21, .option, "⌥["),
        shortcut(0x2F, .option, "⌥."),
        shortcut(0x45, .option, "⌥+"),
    ]

    @Test func optionWithAKeyThatTypesIsRefused() {
        for chord in Self.typingKeys {
            let problem = MagicChord.problem(chord, actionKey: .enter)
            #expect(problem != nil, "\(chord.name) is refused")
            guard let problem else { continue }
            #expect(problem.message(chord, language: "en") == Self.english, "\(chord.name): \(problem.message(chord, language: "en"))")
            #expect(problem.message(chord, language: "zh-Hans") == Self.chinese, "\(chord.name): \(problem.message(chord, language: "zh-Hans"))")
        }
    }

    @Test func theRefusalIsTheSameWithoutAnActionKey() {
        for chord in Self.typingKeys {
            let problem = MagicChord.problem(chord, actionKey: nil)
            #expect(problem != nil, "\(chord.name) is refused with no action key")
        }
    }

    @Test func theMessageNamesNoChord() {
        #expect(!Self.english.contains("⌥E") && !Self.chinese.contains("⌥E"))
        let first = MagicChord.problem(Self.typingKeys[0], actionKey: .enter)
        let second = MagicChord.problem(Self.typingKeys[1], actionKey: .enter)
        #expect(first != nil && first == second, "\(String(describing: first)) and \(String(describing: second))")
    }

    @Test func underEveryRoleOptionStillTypes() {
        let chord = Self.shortcut(0x26, .option, "⌥J")
        for roles in [ModifierRoles.mac, .windows] {
            let problem = MagicChord.problem(chord, actionKey: nil, roles: roles)
            #expect(problem != nil, "\(roles)")
            guard let problem else { continue }
            #expect(problem.message(chord, language: "en") == Self.english, "\(roles)")
        }
    }

    @Test func theCheckRefusesEvenWhenTakersAreGiven() {
        let chord = Self.shortcut(0x0E, .option, "⌥E")
        let taker = MagicChordTaker(kind: .app(bundleID: "com.raycast.macos"), name: "Raycast")
        for takers in [[], [taker]] {
            let check = MagicChord.check(chord, actionKey: .enter, takers: takers)
            guard case let .refused(problem) = check else {
                Issue.record("\(chord.name) with \(takers.count) takers is \(check), wanted refused")
                continue
            }
            #expect(problem.message(chord, language: "en") == Self.english)
        }
    }

    static let digits: [KeyShortcut] = [
        shortcut(0x12, .option, "⌥1"), shortcut(0x1D, .option, "⌥0"), shortcut(0x19, .option, "⌥9"),
        shortcut(0x53, .option, "⌥1"), shortcut(0x52, .option, "⌥0"),
    ]

    @Test func optionWithADigitIsRefusedWithTheOptionReason() {
        for roles in [ModifierRoles.mac, .windows] {
            for chord in Self.digits {
                let problem = MagicChord.problem(chord, actionKey: .enter, roles: roles)
                #expect(problem == .optionTypes, "\(chord.name) (\(chord.keyCode)) \(roles): \(String(describing: problem))")
                guard let problem else { continue }
                #expect(problem.message(chord, language: "en") == Self.english, "\(chord.name) \(roles)")
                #expect(problem.message(chord, language: "zh-Hans") == Self.chinese, "\(chord.name) \(roles)")
            }
        }
    }

    @Test func everyTypingKeyIsRefusedWithTheNewTextUnderEveryRole() {
        for roles in [ModifierRoles.mac, .windows] {
            for chord in Self.typingKeys {
                let problem = MagicChord.problem(chord, actionKey: .enter, roles: roles)
                #expect(problem?.message(chord, language: "en") == Self.english, "\(chord.name) \(roles)")
                #expect(problem?.message(chord, language: "zh-Hans") == Self.chinese, "\(chord.name) \(roles)")
            }
        }
    }

    @Test func theCheckRefusesOptionWithADigitEvenWhenTakersAreGiven() {
        let chord = Self.shortcut(0x12, .option, "⌥1")
        let taker = MagicChordTaker(kind: .app(bundleID: "com.raycast.macos"), name: "Raycast")
        for takers in [[], [taker]] {
            #expect(MagicChord.check(chord, actionKey: .enter, takers: takers) == .refused(.optionTypes), "\(takers.count) takers")
        }
    }

    @Test func thePanelKeyIsTheMainModifierWithR() {
        #expect(MagicChord.problem(Self.shortcut(0x0F, .command, "⌘R"), actionKey: .enter) == .panelKey)
        #expect(MagicChord.problem(Self.shortcut(0x0F, .control, "⌃R"), actionKey: .enter, roles: .windows) == .panelKey)
        #expect(MagicChord.problem(Self.shortcut(0x12, .command, "⌘1"), actionKey: .enter) == .menuShortcut)
    }

    @Test func spaceAndFunctionKeysStayAllowed() {
        let allowed: [KeyShortcut] = [
            Self.shortcut(0x31, .option, "⌥Space"), Self.shortcut(0x60, .option, "⌥F5"), Self.shortcut(0x6F, .option, "⌥F12"),
            Self.shortcut(0x26, .control, "⌃J"), Self.shortcut(0x32, .control, "⌃`"), Self.shortcut(0x31, .control, "⌃Space"),
        ]
        for chord in allowed {
            #expect(MagicChord.problem(chord, actionKey: .enter) == nil, "\(chord.name)")
            #expect(MagicChord.problem(chord, actionKey: nil) == nil, "\(chord.name) with no action key")
        }
    }

    @Test func editingKeysAndEscapeKeepTheirReasons() {
        let editing: [KeyShortcut] = [
            Self.shortcut(0x24, .option, "⌥⏎"), Self.shortcut(0x7B, .option, "⌥←"),
            Self.shortcut(0x30, .option, "⌥⇥"), Self.shortcut(0x33, .option, "⌥⌫"),
        ]
        for chord in editing {
            #expect(MagicChord.problem(chord, actionKey: .enter) == .editingKey, "\(chord.name)")
        }
        #expect(MagicChord.problem(Self.shortcut(0x35, .option, "⌥⎋"), actionKey: .enter) == .escape)
    }

    @Test func commandWithALetterIsStillTheMenuShortcutReason() {
        let chord = Self.shortcut(0x26, .command, "⌘J")
        #expect(MagicChord.problem(chord, actionKey: .enter) == .menuShortcut)
    }

    static let translations: [String: String] = [
        "de": "⌥ mit einem Buchstaben, einer Ziffer oder einem Symbol tippt Zeichen (zum Beispiel Akzente).",
        "es": "⌥ con una letra, un dígito o un símbolo escribe caracteres (por ejemplo, acentos).",
        "fr": "⌥ avec une lettre, un chiffre ou un symbole tape des caractères (par exemple des accents).",
        "ja": "⌥ と文字、数字、記号のキーで文字が入力されます（たとえばアクセント記号）。",
        "ko": "⌥와 글자, 숫자 또는 기호 키를 함께 누르면 문자가 입력됩니다(예: 악센트 부호).",
        "pt-BR": "⌥ com uma letra, um dígito ou um símbolo digita caracteres (por exemplo, acentos).",
        "zh-Hant": "⌥ 加字母、數字或符號會打出字元（例如重音符號）。",
    ]

    @Test func theCatalogHoldsTheMessageInEveryLanguage() throws {
        let strings = try Cleanup079FalseTextAcceptanceTests.strings()
        let entry = try #require(Cleanup079FalseTextAcceptanceTests.entry(Self.english, in: strings), "no live catalog entry")
        #expect(entry["comment"] as? String == Self.chinese)
        let translated = Cleanup079FalseTextAcceptanceTests.translations(entry)
        #expect(Set(Self.translations.keys) == Set(Cleanup079FalseTextAcceptanceTests.others))
        for (language, text) in Self.translations {
            #expect(translated[language] == text, "\(language): \(translated[language] ?? "none")")
        }
    }
}

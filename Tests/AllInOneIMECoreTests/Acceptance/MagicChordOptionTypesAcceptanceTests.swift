import Foundation
import Testing
@testable import AllInOneIMECore

struct MagicChordOptionTypesAcceptanceTests {
    static func english(_ chord: KeyShortcut) -> String { "\(MagicChord.name(chord, language: "en")) types a character." }
    static func chinese(_ chord: KeyShortcut) -> String { "\(MagicChord.name(chord, language: "zh-Hans")) 会打出字符。" }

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
            #expect(problem.message(chord, language: "en") == Self.english(chord), "\(chord.name): \(problem.message(chord, language: "en"))")
            #expect(problem.message(chord, language: "zh-Hans") == Self.chinese(chord), "\(chord.name): \(problem.message(chord, language: "zh-Hans"))")
        }
    }

    @Test func theRefusalIsTheSameWithoutAnActionKey() {
        for chord in Self.typingKeys {
            let problem = MagicChord.problem(chord, actionKey: nil)
            #expect(problem != nil, "\(chord.name) is refused with no action key")
        }
    }

    @Test func theMessageNamesTheChord() {
        #expect(Self.english(Self.typingKeys[0]) == "⌥E types a character." && Self.chinese(Self.typingKeys[0]) == "⌥E 会打出字符。")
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
            #expect(problem.message(chord, language: "en") == Self.english(chord), "\(roles)")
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
            #expect(problem.message(chord, language: "en") == Self.english(chord))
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
                #expect(problem.message(chord, language: "en") == Self.english(chord), "\(chord.name) \(roles)")
                #expect(problem.message(chord, language: "zh-Hans") == Self.chinese(chord), "\(chord.name) \(roles)")
            }
        }
    }

    @Test func everyTypingKeyIsRefusedWithTheNewTextUnderEveryRole() {
        for roles in [ModifierRoles.mac, .windows] {
            for chord in Self.typingKeys {
                let problem = MagicChord.problem(chord, actionKey: .enter, roles: roles)
                #expect(problem?.message(chord, language: "en") == Self.english(chord), "\(chord.name) \(roles)")
                #expect(problem?.message(chord, language: "zh-Hans") == Self.chinese(chord), "\(chord.name) \(roles)")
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
            Self.shortcut(0x32, .control, "⌃`"), Self.shortcut(0x31, .control, "⌃Space"),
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

    @Test func theOldOptionReasonIsNoLongerALiveCatalogEntry() throws {
        let strings = try Cleanup079FalseTextAcceptanceTests.strings()
        let old = "⌥ with a letter, digit or symbol types characters (for example accents)."
        #expect(Cleanup079FalseTextAcceptanceTests.entry(old, in: strings) == nil, "\"\(old)\" is still live")
    }
}

import Foundation
import Testing
@testable import AllInOneIMECore
import AllInOneIMETestSupport

@Suite(.serialized, SuggestionsOneAtATime())
struct MagicCharacterNoneAcceptanceTests {
    typealias Chord = MagicChordAcceptanceTests
    typealias Base = TriggerPunctuationAcceptanceTests

    static func host(trigger: String = "~", on: Bool = false, input: Language = .english) -> FakeHost {
        var config = Config.default
        config.uiLanguage = "en"
        config.autocomplete = false
        config.commandTrigger = trigger
        config.magicChord = Chord.chord
        config.commandTriggerOn = on
        config.setOrder([Language.chinese, .english])
        config.defaultInput = input
        let settled = config
        let engine = Base.RimeIcePunctuationEngine()
        var services = SessionServices(loadSettings: { settled })
        services.levelOne = { .engine(engine) }
        services.programInstalled = { _ in true }
        let host = FakeHost(services: services)
        host.appTypesKeys = true
        host.focus()
        return host
    }

    static func idle(_ host: FakeHost) -> Bool {
        host.composer.draft.isEmpty && !host.composer.isComposing && (host.panel?.rows ?? []).isEmpty
    }

    @Test func theComposerKnowsTheFlagAndItDefaultsToOn() {
        let composer = Composer(engine: FakeEngine(), actionKey: .enter)
        #expect(composer.commandTriggerOn)
        composer.commandTriggerOn = false
        #expect(!composer.commandTriggerOn)
    }

    @Test(arguments: Base.otherTriggers + ["@"])
    func withTheCharacterNoneItIsTypedAtTheStartOfALine(trigger: String) async {
        await Chord.inEnglish {
            let host = Self.host(trigger: trigger)
            host.press(Base.key(trigger))
            #expect(host.document == trigger && Self.idle(host), "document \(host.document.debugDescription), \(host.composer.draft)")
        }
    }

    @Test(arguments: Base.otherTriggers + ["@"])
    func withTheCharacterOnTheSameKeyOpensTheList(trigger: String) async {
        await Chord.inEnglish {
            let host = Self.host(trigger: trigger, on: true)
            host.press(Base.key(trigger))
            #expect(host.document.isEmpty && host.composer.draft == trigger && host.panel?.rows.isEmpty == false)
        }
    }

    @Test func afterALineBreakTheCharacterIsStillTypedWhenNone() async {
        await Chord.inEnglish {
            let host = Self.host()
            host.document = "ab\n"
            host.press(Base.key("~"))
            #expect(host.document == "ab\n~" && Self.idle(host), "document \(host.document.debugDescription)")
        }
    }

    @Test(arguments: Base.punctuationTriggers)
    func inChineseInputTheTriggerIsChinesePunctuationWhenNone(trigger: String) async {
        await Chord.inEnglish {
            let host = Self.host(trigger: trigger, input: .chinese)
            #expect(host.composer.input == .language(.chinese))
            host.press(Base.key(trigger))
            let mark = Base.punctuation[trigger] ?? trigger
            #expect(host.document == mark && Self.idle(host), "\(trigger): document \(host.document.debugDescription), draft \(host.composer.draft)")
        }
    }

    @Test(arguments: Base.punctuationTriggers)
    func inChineseInputTheTriggerOpensTheListWhenOn(trigger: String) async {
        await Chord.inEnglish {
            let host = Self.host(trigger: trigger, on: true, input: .chinese)
            host.press(Base.key(trigger))
            #expect(host.document.isEmpty && host.composer.draft == trigger, "\(trigger): \(host.document.debugDescription)")
        }
    }

    @Test func theChordStillOpensWithPreeditAndTheCharacterNone() async {
        await Chord.inEnglish {
            let host = Self.host()
            #expect(host.press(Chord.chordKey))
            #expect(host.document.isEmpty && host.composer.draft == "~" && host.preedit == "~" && host.panel?.rows.isEmpty == false,
                    "document \(host.document.debugDescription), draft \(host.composer.draft), preedit \(host.preedit)")
            host.type("tr")
            host.press(FakeHost.escape)
            #expect(host.document == "tr" && Self.idle(host), "document \(host.document.debugDescription)")
        }
    }

    @Test func theChordOpensRightAfterAWordWhenTheCharacterIsNone() async {
        await Chord.inEnglish {
            let host = Self.host()
            host.type("ab")
            #expect(host.press(Chord.chordKey))
            #expect(host.document == "ab" && host.composer.draft == "~" && host.panel?.rows.isEmpty == false)
        }
    }

    @Test func theCharacterKeyAsksNothingOfTheFieldWhenNone() async {
        await Chord.inEnglish {
            for on in [true, false] {
                let host = Self.host(on: on)
                host.readsWhatIsWanted = true
                host.document = "hello world"
                host.selection = 6..<11
                let wanted = host.session.fieldWants(for: Base.key("~"), given: FieldContext(read: .secure))
                if on {
                    #expect(wanted.contains(.beforeCaret), "on: \(wanted)")
                } else {
                    #expect(!wanted.contains(.beforeCaret) && !wanted.contains(.selection) && !wanted.contains(.selectedRange)
                            && !wanted.contains(.passwordField), "none: \(wanted)")
                }
            }
        }
    }

    @Test func theChordKeysWantsAreTheSameWhenTheCharacterIsNone() async {
        await Chord.inEnglish {
            let none = Self.host()
            let on = Self.host(on: true)
            for host in [none, on] {
                host.readsWhatIsWanted = true
                host.document = "hello world"
                host.selection = 6..<11
            }
            let wantedNone = none.session.fieldWants(for: Chord.chordKey, given: FieldContext(read: .secure))
            let wantedOn = on.session.fieldWants(for: Chord.chordKey, given: FieldContext(read: .secure))
            #expect(wantedNone == wantedOn && !wantedNone.contains(.beforeCaret), "none \(wantedNone), on \(wantedOn)")
        }
    }

    @Test(arguments: Base.punctuationTriggers + ["@", "~"], [true, false])
    func theComposerOpensTheListOnlyWhileTheCharacterIsOn(trigger: String, on: Bool) {
        let (composer, _) = Base.composer(trigger: trigger, before: nil)
        composer.setInputMode(.english)
        composer.commandTriggerOn = on
        let response = composer.handleKeyDown(Base.key(trigger))
        if on {
            #expect(response.handled && composer.draft == trigger, "\(trigger): draft \(composer.draft)")
        } else {
            #expect(!response.handled && composer.draft.isEmpty && !composer.isComposing, "\(trigger): draft \(composer.draft)")
        }
    }

    @Test func theTakenTextsWhenTheCharacterIsNoneAreForTheCard() {
        let raycast = MagicChordTaker(kind: .app(bundleID: "com.raycast.macos"), name: "Raycast")
        let chord = KeyShortcut(keyCode: 0x31, modifiers: .option, name: "⌥Space")
        let off = MagicKeyText.cardTakenOff(chord: chord, takers: [raycast], language: "en")
        let on = MagicKeyText.cardTakenNext(trigger: "~", language: "en")
        #expect(off == "Raycast uses ⌥␣, so the magic key doesn't work. Click Change." && on == "At line start, ~ still works.", "\(off) / \(on)")
    }
}

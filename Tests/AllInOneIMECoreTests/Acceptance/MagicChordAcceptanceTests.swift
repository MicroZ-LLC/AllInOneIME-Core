import Foundation
import Testing
@testable import AllInOneIMECore
import AllInOneIMETestSupport

@Suite(.serialized, SuggestionsOneAtATime())
struct MagicChordAcceptanceTests {
    static let chord = KeyShortcut(keyCode: 0x31, modifiers: .option, name: "⌥Space")
    static let chordKey = KeyEvent(keyCode: 0x31, characters: "\u{00A0}", charactersIgnoringModifiers: " ", modifiers: .option)
    static let now = Date(timeIntervalSince1970: 1_800_000_000)

    static func tilde() -> KeyEvent { TriggerPunctuationAcceptanceTests.key("~") }

    static func host(trigger: String = "~", chord: KeyShortcut? = MagicChordAcceptanceTests.chord,
                     input: Language = .english, history: Bool = false,
                     adjust: (inout Config) -> Void = { _ in }) -> FakeHost {
        var config = Config.default
        config.uiLanguage = "en"
        config.commandTrigger = trigger
        config.magicChord = chord
        config.setOrder([Language.chinese, .english])
        config.defaultInput = input
        adjust(&config)
        let settled = config
        let engine = FakeEngine()
        var services = SessionServices(loadSettings: { settled })
        services.levelOne = { .engine(engine) }
        services.programInstalled = { _ in true }
        let host = FakeHost(services: services)
        host.appTypesKeys = true
        if history {
            host.clipboardNow = now
            host.clipboardHistory = ["gamma", "beta"].enumerated().map {
                ClipboardHistoryItem(text: $1, copiedAt: now - 300 - Double($0) * 60)
            }
            host.clipboard = .text("gamma")
            host.keepClipboardHistory()
        }
        host.focus()
        return host
    }

    static func inEnglish(_ body: () throws -> Void) async rethrows { try await withInterfaceLanguage("en", body) }

    static func idle(_ host: FakeHost) -> Bool { host.composer.draft.isEmpty && !host.composer.isComposing }

    static func commits(_ outputs: ArraySlice<SessionOutput>) -> [String] {
        outputs.compactMap { if case let .commit(text) = $0 { text } else { nil } }
    }

    static func reads(_ outputs: ArraySlice<SessionOutput>) -> [Int] {
        outputs.compactMap { if case let .readClipboard(id) = $0 { id } else { nil } }
    }

    static func fieldReads(_ outputs: ArraySlice<SessionOutput>) -> [SessionOutput] {
        outputs.filter {
            switch $0 {
            case .readBeforeRun, .readCaretOffset: true
            default: false
            }
        }
    }

    @Test func theChordOpensTheCommandsAtTheStartOfAnEmptyField() async {
        await Self.inEnglish {
            let host = Self.host()
            let before = host.outputs.count
            #expect(host.press(Self.chordKey), "the chord is the input method's")
            #expect(host.document.isEmpty && host.composer.draft == "~" && host.preedit.isEmpty,
                    "document \(host.document.debugDescription), draft \(host.composer.draft.debugDescription), preedit \(host.preedit)")
            #expect(host.panel?.rows.isEmpty == false, "the commands are listed")
            #expect(Self.commits(host.outputs[before...]).isEmpty, "nothing is put into the field: \(Array(host.outputs[before...]))")
        }
    }

    @Test func theChordOpensRightAfterAWord() async {
        await Self.inEnglish {
            let typed = Self.host()
            typed.type("ab")
            #expect(typed.document == "ab")
            #expect(typed.press(Self.chordKey))
            #expect(typed.document == "ab" && typed.composer.draft == "~" && typed.panel?.rows.isEmpty == false,
                    "document \(typed.document.debugDescription), draft \(typed.composer.draft.debugDescription)")

            let read = Self.host(trigger: "@")
            read.readsWhatIsWanted = true
            read.document = "bob"
            #expect(read.press(Self.chordKey))
            #expect(read.document == "bob" && read.composer.draft == "@" && read.panel?.rows.isEmpty == false,
                    "document \(read.document.debugDescription), draft \(read.composer.draft.debugDescription)")
        }
    }

    @Test func theChordNeverAsksForTheCharacterBeforeTheCaret() async {
        await Self.inEnglish {
            let host = Self.host()
            host.readsWhatIsWanted = true
            host.document = "hello world"
            host.selection = 6..<11
            let wanted = host.session.fieldWants(for: Self.chordKey, given: FieldContext(read: .secure))
            #expect(!wanted.contains(.beforeCaret), "\(wanted)")
            let told = host.context(wantedFor: Self.chordKey)
            #expect(!told.read.contains(.beforeCaret), "\(told.read)")
            #expect(told.read.contains(.selection) && told.read.contains(.selectedRange), "\(told.read)")
            let before = host.outputs.count
            #expect(host.press(Self.chordKey))
            #expect(Self.fieldReads(host.outputs[before...]).isEmpty, "\(Array(host.outputs[before...]))")
            #expect(host.caretOffsetReads.isEmpty)
        }
    }

    @Test func aSelectionIsWhatTheCommandWorksOnAfterTheChord() async {
        await Self.inEnglish {
            let host = Self.host()
            host.readsWhatIsWanted = true
            host.document = "hello world"
            host.selection = 6..<11
            #expect(host.press(Self.chordKey))
            #expect(host.composer.selection?.text == "world" && host.composer.draft == "~" && host.panel?.rows.isEmpty == false,
                    "selection \(String(reflecting: host.composer.selection?.text)), draft \(host.composer.draft.debugDescription)")
            #expect(host.document == "hello world")
        }
    }

    @Test func afterTheChordEveryKeyIsTheInputMethods() async {
        await Self.inEnglish {
            let host = Self.host()
            #expect(host.press(Self.chordKey))
            host.type("tr")
            #expect(host.document.isEmpty && host.composer.draft == "~tr",
                    "document \(host.document.debugDescription), draft \(host.composer.draft.debugDescription)")
            #expect(host.press(backspaceKey))
            #expect(host.composer.draft == "~t" && host.document.isEmpty, "draft \(host.composer.draft.debugDescription)")
            #expect(host.press(FakeHost.down))
            #expect(host.document.isEmpty)
            #expect(host.press(FakeHost.enter))
            #expect(!host.document.contains("\r") && !host.document.contains("\n"), "document \(host.document.debugDescription)")
        }
    }

    @Test func afterTheChordControlVOpensClipboardHistoryInTheCommand() async {
        await Self.inEnglish {
            let host = Self.host(history: true)
            #expect(host.press(Self.chordKey))
            let before = host.outputs.count
            #expect(host.press(FakeHost.controlV), "the paste key is taken after the chord")
            let ids = Self.reads(host.outputs[before...])
            #expect(ids.count == 1 && ids.allSatisfy { $0 < 0 }, "\(Array(host.outputs[before...]))")
            #expect(host.panel?.rows.map(\.text) == ["gamma", "beta"], "\(host.panel?.rows.map(\.text) ?? [])")
            #expect(host.document.isEmpty && host.composer.draft == "~",
                    "document \(host.document.debugDescription), draft \(host.composer.draft.debugDescription)")
        }
    }

    @Test func escAndRightArrowLeaveWhatWasTypedWithoutTheTrigger() async {
        await Self.inEnglish {
            let typed = Self.host()
            typed.press(Self.chordKey)
            typed.type("tr")
            typed.press(FakeHost.escape)
            #expect(typed.document == "tr" && Self.idle(typed), "document \(typed.document.debugDescription)")

            let lone = Self.host()
            lone.press(Self.chordKey)
            lone.press(FakeHost.escape)
            #expect(lone.document.isEmpty && Self.idle(lone), "document \(lone.document.debugDescription)")

            let arrow = Self.host()
            arrow.press(Self.chordKey)
            arrow.press(FakeHost.right)
            #expect(arrow.document.isEmpty && Self.idle(arrow), "document \(arrow.document.debugDescription)")

            let shortcut = Self.host()
            shortcut.press(Self.chordKey)
            shortcut.type("tr")
            shortcut.press(KeyEvent(keyCode: 0x00, characters: "a", modifiers: .command))
            #expect(shortcut.document.hasPrefix("tr") && !shortcut.document.contains("~"),
                    "document \(shortcut.document.debugDescription)")
        }
    }

    @Test func theCharacterLeavesItsTriggerInTheFieldOnEsc() async {
        await Self.inEnglish {
            let host = Self.host(chord: nil)
            host.press(Self.tilde())
            #expect(host.document.isEmpty && host.composer.draft == "~", "the premise: the character opened the list")
            host.type("tr")
            host.press(FakeHost.escape)
            #expect(host.document == "~tr" && Self.idle(host), "document \(host.document.debugDescription)")
        }
    }

    @Test func whilePinyinIsComposedTheChordPutsItInThenOpens() async {
        await Self.inEnglish {
            let host = Self.host(input: .chinese)
            host.type("nihao")
            #expect(host.composer.isComposing && host.document.isEmpty)
            #expect(host.press(Self.chordKey))
            #expect(host.document == "你好" && host.composer.draft == "~" && host.panel?.rows.isEmpty == false,
                    "document \(host.document.debugDescription), draft \(host.composer.draft.debugDescription)")
        }
    }

    @Test func withAPanelOpenTheChordDoesNothing() async {
        await Self.inEnglish {
            let host = Self.host()
            host.press(Self.chordKey)
            host.type("tr")
            #expect(host.press(Self.chordKey), "consumed")
            #expect(host.composer.draft == "~tr" && host.document.isEmpty,
                    "draft \(host.composer.draft.debugDescription), document \(host.document.debugDescription)")

            let held = Self.host()
            let repeated = KeyEvent(keyCode: 0x31, characters: "\u{00A0}", charactersIgnoringModifiers: " ", modifiers: .option,
                                    isRepeat: true)
            held.press(repeated)
            #expect(Self.idle(held) && held.document.isEmpty, "a key repeat doesn't open: draft \(held.composer.draft.debugDescription)")
        }
    }

    @Test func theChordIsTheActionKeyToo() async {
        await Self.inEnglish {
            let acting = Self.host(trigger: "@") { $0.actionKey = .optionSpace }
            #expect(acting.press(Self.chordKey))
            #expect(acting.composer.draft == "@", "idle, the chord opens: \(acting.composer.draft.debugDescription)")
            acting.type("improve rough words")
            #expect(acting.composer.phase == .drafting, "\(acting.composer.phase)")
            #expect(acting.press(Self.chordKey))
            #expect(acting.composer.phase != .drafting, "the press runs the command as the action key does: \(acting.composer.phase)")

            let plain = Self.host(trigger: "@")
            plain.press(Self.chordKey)
            plain.type("improve rough words")
            #expect(plain.press(Self.chordKey))
            #expect(plain.composer.phase == .drafting, "without the action key the chord does nothing: \(plain.composer.phase)")
        }
    }

    @Test func onlyTheExactCombinationMatches() async {
        await Self.inEnglish {
            let space = Self.host()
            space.press(FakeHost.space)
            #expect(space.document == " " && Self.idle(space), "document \(space.document.debugDescription)")

            let shifted = Self.host()
            let withShift = KeyEvent(keyCode: 0x31, characters: "\u{00A0}", charactersIgnoringModifiers: " ",
                                     modifiers: [.option, .shift])
            #expect(!shifted.press(withShift) && Self.idle(shifted), "⌥⇧Space is not the chord")

            let control = Self.host()
            let withControl = KeyEvent(keyCode: 0x31, characters: " ", charactersIgnoringModifiers: " ", modifiers: .control)
            #expect(!control.press(withControl) && Self.idle(control), "⌃Space is not the chord")

            let caps = Self.host()
            let withCaps = KeyEvent(keyCode: 0x31, characters: "\u{00A0}", charactersIgnoringModifiers: " ",
                                    modifiers: [.option, .capsLock])
            #expect(caps.press(withCaps) && caps.composer.draft == "~", "Caps Lock is ignored")

            let accent = KeyShortcut(keyCode: 0x32, modifiers: .option, name: "⌥`")
            let iso = Self.host(chord: accent)
            let isoKey = KeyEvent(keyCode: 0x0A, usage: accent.usage, characters: "`", charactersIgnoringModifiers: "`",
                                  modifiers: .option)
            #expect(iso.press(isoKey) && iso.composer.draft == "~", "the usage decides, not the key code")
        }
    }

    @Test func releasingTheModifierAfterTheChordFiresNoTap() async {
        await Self.inEnglish {
            let option = Self.host(input: .chinese) { $0.actionKey = .optionTap }
            option.modifiers(ModifierChange(key: .modifier(.option, .left), modifiers: [.option, .leftOption], timestamp: 100))
            #expect(option.press(Self.chordKey))
            option.modifiers(ModifierChange(key: .modifier(.option, .left), modifiers: [], timestamp: 100.1))
            #expect(option.composer.draft == "~" && option.preedit.isEmpty
                        && option.panel?.input == PanelModel.Input(text: "", caret: 0) && option.panel?.rows.isEmpty == false,
                    "draft \(option.composer.draft.debugDescription), preedit \(option.preedit)")
            #expect(option.composer.phase == .drafting && option.document.isEmpty, "\(option.composer.phase)")

            let shift = KeyShortcut(keyCode: 0x60, modifiers: .shift, name: "⇧F5")
            let switching = Self.host(chord: shift, input: .chinese) { $0.switchKey = .shift }
            let before = switching.composer.input
            let shiftF5 = KeyEvent(keyCode: 0x60, characters: "\u{F708}", modifiers: .shift)
            switching.modifiers(ModifierChange(key: .modifier(.shift, .left), modifiers: [.shift, .leftShift], timestamp: 100))
            #expect(switching.press(shiftF5))
            switching.modifiers(ModifierChange(key: .modifier(.shift, .left), modifiers: [], timestamp: 100.1))
            #expect(switching.composer.input == before, "\(switching.composer.input) after \(before)")
            #expect(switching.composer.draft == "~")
        }
    }

    @Test func inAPasswordFieldTheChordGoesToTheApp() async {
        await Self.inEnglish {
            let host = Self.host()
            host.secure = true
            #expect(!host.press(Self.chordKey), "the app gets the key")
            #expect(Self.idle(host) && (host.panel?.rows ?? []).isEmpty)
        }
    }

    @Test func inEnglishInputTheChordOpensTheSame() async {
        await Self.inEnglish {
            let host = Self.host(input: .english)
            #expect(host.composer.input == .language(.english))
            #expect(host.press(Self.chordKey) && host.composer.draft == "~" && host.panel?.rows.isEmpty == false)
        }
    }

    @Test func inCodeInputTheChordOpensTheSame() async throws {
        try await Self.inEnglish {
            let world = SuggestionsWorld(input: .chinese)
            world.addCode("python", packs: [try CodeInputTests.shipped("python")])
            world.config.magicChord = Self.chord
            world.config.commandTrigger = "~"
            let field = world.codeField()
            #expect(field.host.composer.input == .code)
            #expect(field.press(Self.chordKey) && field.host.composer.draft == "~" && !field.rows.isEmpty,
                    "draft \(field.host.composer.draft.debugDescription)")
            #expect(field.document.isEmpty)
        }
    }

    @Test func withoutAChordTheOptionSpaceKeyIsTheAppsAsToday() async {
        await Self.inEnglish {
            let host = Self.host(chord: nil)
            #expect(!host.press(Self.chordKey))
            #expect(host.document == "\u{00A0}" && Self.idle(host), "document \(host.document.debugDescription)")
        }
    }
}

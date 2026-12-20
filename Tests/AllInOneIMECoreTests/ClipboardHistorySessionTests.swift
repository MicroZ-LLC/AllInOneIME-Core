import Foundation
import Testing
@testable import AllInOneIMECore
import AllInOneIMETestSupport

@Suite(.serialized)
struct ClipboardHistorySessionTests {
    final class Settings: @unchecked Sendable {
        var config: Config
        init() {
            config = .default
            config.uiLanguage = "en"
            config.setOrder([Language.chinese, .english])
        }
    }

    static let now = Date(timeIntervalSince1970: 1_800_000_000)

    func host(_ history: [String] = ["gamma", "beta", "alpha"], clipboard: ClipboardContent? = nil, settings: Settings = Settings(),
              terminal: Bool = false, _ adjust: (inout SessionServices) -> Void = { _ in }) -> FakeHost {
        let engine = FakeEngine()
        var services = SessionServices(loadSettings: { settings.config })
        services.levelOne = { .engine(engine) }
        services.programInstalled = { _ in true }
        adjust(&services)
        let host = FakeHost(services: services)
        host.terminal = terminal
        host.clipboardNow = Self.now
        host.clipboardHistory = history.enumerated().map { ClipboardHistoryItem(text: $1, copiedAt: Self.now - 300 - Double($0) * 60) }
        host.clipboard = clipboard ?? history.first.map(ClipboardContent.text) ?? .none
        host.keepClipboardHistory()
        host.focus()
        return host
    }

    func inEnglish(_ body: () throws -> Void) async rethrows { try await withInterfaceLanguage("en", body) }

    func texts(_ host: FakeHost) -> [String] { host.panel?.rows.map(\.text) ?? [] }
    func labels(_ host: FakeHost) -> [String] { host.panel?.rows.map(\.label) ?? [] }
    func readsWithin(_ outputs: ArraySlice<SessionOutput>) -> [Int] {
        outputs.compactMap { if case let .readClipboard(id) = $0 { id } else { nil } }
    }

    func pickImprove(_ host: FakeHost) {
        host.press(FakeHost.at)
        host.type("i")
        host.press(FakeHost.tab)
    }

    @Test func controlVShowsTheHistoryNewestFirst() async {
        await inEnglish {
            let host = host()
            let before = host.outputs.count
            #expect(host.press(FakeHost.controlV), "⌃V is taken")
            let outputs = host.outputs[before...]
            #expect(readsWithin(outputs).count == 1 && readsWithin(outputs).allSatisfy { $0 < 0 }, "\(Array(outputs))")
            #expect(outputs.contains(.rowsTookKey))
            #expect(texts(host) == ["gamma", "beta", "alpha"] && host.panel?.highlighted == 0, "\(texts(host))")
            #expect(host.panel?.rows.map(\.comment) == ["5 chars · 5 min ago", "4 chars · 6 min ago", "5 chars · 7 min ago"],
                    "\(host.panel?.rows.map(\.comment) ?? [])")
            #expect(host.panel?.detail == "Clipboard" && labels(host) == ["", "", ""], "\(host.panel?.detail ?? "-")")
            #expect(host.panel?.footer.contains("⇧↓") == true, "\(host.panel?.footer ?? "-")")
            #expect(host.document.isEmpty)
        }
    }

    @Test func returnPutsInTheChosenRow() async {
        await inEnglish {
            let host = host()
            host.press(FakeHost.controlV)
            let before = host.outputs.count
            #expect(host.press(FakeHost.enter))
            let outputs = Array(host.outputs[before...])
            #expect(host.document == "gamma" && host.panel == nil, "\(host.document)")
            #expect(outputs.firstIndex(of: .rowByKey).map { $0 < (outputs.firstIndex(of: .commit("gamma")) ?? -1) } == true, "\(outputs)")
            let down = self.host()
            down.press(FakeHost.controlV)
            #expect(down.press(FakeHost.down) && down.panel?.highlighted == 1)
            #expect(down.press(FakeHost.tab) && down.document == "beta", "\(down.document)")
            let keypad = self.host()
            keypad.press(FakeHost.controlV)
            keypad.press(FakeHost.down)
            keypad.press(FakeHost.down)
            #expect(keypad.press(KeyEvent(keyCode: VirtualKey.keypadEnter, characters: "\u{3}")) && keypad.document == "alpha", "\(keypad.document)")
        }
    }

    @Test func arrowsGoAroundTheEnds() async {
        await inEnglish {
            let host = host()
            host.press(FakeHost.controlV)
            let before = host.outputs.count
            #expect(host.press(FakeHost.up) && host.panel?.highlighted == 2, "↑ on the first: the last")
            #expect(host.press(FakeHost.down) && host.panel?.highlighted == 0, "↓ on the last: the first")
            #expect(host.outputs[before...].filter { $0 == .rowsTookKey }.count == 2)
        }
    }

    @Test func shiftArrowsSelectSeveralPutInOldestFirst() async {
        await inEnglish {
            let host = host(["third", "second\n", "first"])
            host.press(FakeHost.controlV)
            #expect(host.press(FakeHost.shiftDown) && host.press(FakeHost.shiftDown))
            #expect(labels(host) == ["✓", "✓", "✓"] && host.panel?.highlighted == 2, "\(labels(host))")
            #expect(host.panel?.detail == "Clipboard · 3 selected", "\(host.panel?.detail ?? "-")")
            #expect(host.press(FakeHost.shiftDown) && host.panel?.highlighted == 2, "⇧↓ stops at the last")
            #expect(host.press(FakeHost.enter))
            #expect(host.document == "first\nsecond\nthird", "\(host.document.debugDescription)")

            let back = self.host(["c", "b", "a"])
            back.press(FakeHost.controlV)
            back.press(FakeHost.down)
            back.press(FakeHost.shiftDown)
            back.press(FakeHost.shiftUp)
            back.press(FakeHost.shiftUp)
            #expect(labels(back) == ["✓", "✓", ""] && back.panel?.highlighted == 0, "from the row chosen, both ways: \(labels(back))")
            #expect(back.press(FakeHost.shiftUp) && back.panel?.highlighted == 0, "⇧↑ stops at the first")
            back.press(FakeHost.enter)
            #expect(back.document == "b\nc", "\(back.document.debugDescription)")

            let ended = self.host(["c", "b", "a"])
            ended.press(FakeHost.controlV)
            ended.press(FakeHost.shiftDown)
            ended.press(FakeHost.down)
            #expect(labels(ended) == ["", "", ""] && ended.panel?.highlighted == 2 && ended.panel?.detail == "Clipboard")
            ended.press(FakeHost.enter)
            #expect(ended.document == "a")
        }
    }

    @Test func oneRowGoesInAsCopied() async {
        await inEnglish {
            let host = host(["line one\nline two\n"])
            host.press(FakeHost.controlV)
            #expect(texts(host) == ["line one"] && host.panel?.rows.first?.comment.hasPrefix("+1 line ·") == true,
                    "\(host.panel?.rows.first?.comment ?? "-")")
            host.press(FakeHost.enter)
            #expect(host.document == "line one\nline two\n")
        }
    }

    @Test func rightEscapeAndControlVAgain() async {
        await inEnglish {
            for key in [FakeHost.right, FakeHost.escape] {
                let host = host()
                host.press(FakeHost.controlV)
                let before = host.outputs.count
                #expect(host.press(key) && host.panel == nil && host.document.isEmpty)
                #expect(host.outputs[before...].contains(.rowsTookKey))
            }
            let again = host()
            again.press(FakeHost.controlV)
            #expect(again.press(FakeHost.controlV) && again.pasteKeysPassed == 1, "⌃V again: the app's own paste")
            #expect(again.panel == nil && again.document.isEmpty)
            #expect(again.press(FakeHost.controlV) && again.panel != nil, "and the next ⌃V shows it again")
            let without = host()
            without.passesPasteKey = false
            without.press(FakeHost.controlV)
            #expect(!without.press(FakeHost.controlV) && without.pasteKeysPassed == 0, "without Accessibility ⌃V again is the app's")

            let digit = host()
            digit.composer.setInputMode(.english)
            digit.appTypesKeys = true
            digit.press(FakeHost.controlV)
            #expect(digit.press(KeyEvent(keyCode: 0x12, characters: "1")), "a digit filters the rows")
            #expect(digit.panel?.input?.text == "1" && digit.panel?.rows.isEmpty == true && digit.document.isEmpty,
                    "\(digit.document)")
            #expect(!digit.outputs.contains(.rowByKey), "never picking")
            let space = host()
            space.composer.setInputMode(.english)
            space.appTypesKeys = true
            space.press(FakeHost.controlV)
            #expect(!space.press(FakeHost.space), "Space is typed by the app")
            #expect(space.document == " " && space.panel == nil, "\(space.document)")
        }
    }

    @Test func clickAndWheel() async {
        await inEnglish {
            let host = host()
            host.press(FakeHost.controlV)
            host.press(FakeHost.shiftDown)
            host.send(.pick(2))
            #expect(host.document == "alpha" && host.panel == nil, "\(host.document)")
            #expect(!host.outputs.contains(.rowByKey), "no key put it in")

            let wheel = self.host()
            wheel.press(FakeHost.controlV)
            wheel.send(.scroll(1))
            #expect(wheel.panel?.highlighted == 1)
            wheel.send(.scroll(10))
            #expect(wheel.panel?.highlighted == 2, "stops at the last")
            wheel.send(.scroll(-10))
            #expect(wheel.panel?.highlighted == 0, "and at the first")
        }
    }

    @Test func moreThanFiveScroll() async {
        await inEnglish {
            let host = host((1...12).map { "item \($0)" })
            host.press(FakeHost.controlV)
            #expect(texts(host) == (1...5).map { "item \($0)" } && host.panel?.detail == "Clipboard · 1–5 / 12", "\(host.panel?.detail ?? "-")")
            for _ in 1...5 { host.press(FakeHost.down) }
            #expect(texts(host) == (2...6).map { "item \($0)" } && host.panel?.highlighted == 4 && host.panel?.detail == "Clipboard · 2–6 / 12")
            host.press(FakeHost.up)
            for _ in 1...5 { host.press(FakeHost.up) }
            #expect(texts(host).last == "item 12" && host.panel?.detail == "Clipboard · 8–12 / 12", "around to the last: \(texts(host))")
        }
    }

    @Test func theLimitShows() async {
        await inEnglish {
            let settings = Settings()
            settings.config.clipboardHistoryLimit = 2
            let host = host((1...8).map { "item \($0)" }, settings: settings)
            host.press(FakeHost.controlV)
            #expect(settings.config.clipboardHistoryKept == 5)
            #expect(host.panel?.detail == "Clipboard" && texts(host).count == 5, "5 at least: \(texts(host))")
        }
    }

    @Test func theClipboardsTextComesFirst() async {
        await inEnglish {
            let new = host(clipboard: .text("delta"))
            new.press(FakeHost.controlV)
            #expect(texts(new) == ["delta", "gamma", "beta", "alpha"] && new.panel?.rows.first?.comment == "5 chars · on the clipboard",
                    "\(texts(new)) \(new.panel?.rows.first?.comment ?? "-")")
            new.press(FakeHost.enter)
            #expect(new.document == "delta")
            let older = host(clipboard: .text("alpha"))
            older.press(FakeHost.controlV)
            #expect(texts(older) == ["alpha", "gamma", "beta"], "\(texts(older))")
            let blank = host(clipboard: .text("  \n "))
            blank.press(FakeHost.controlV)
            #expect(texts(blank) == ["gamma", "beta", "alpha"], "\(texts(blank))")
        }
    }

    @Test func whatARowSays() async {
        await inEnglish {
            let long = String(repeating: "x", count: 100)
            let host = host(["\n\n  \(long)  \nsecond\nthird"])
            host.clipboardHistory[0].copiedAt = Self.now - 2 * 3600
            host.press(FakeHost.controlV)
            #expect(texts(host) == [String(repeating: "x", count: 80) + "…"], "\(texts(host))")
            #expect(host.panel?.rows.first?.comment == "+2 lines · 2 hr ago", "\(host.panel?.rows.first?.comment ?? "-")")
        }
    }

    @Test func theFirstShowingSaysWhereItIsKept() async {
        await inEnglish {
            let host = host()
            host.firstClipboardPanel = true
            host.press(FakeHost.controlV)
            #expect(host.panel?.footer == "Kept on this Mac only; turn it off in Settings → Common → Clipboard history",
                    "\(host.panel?.footer ?? "-")")
            host.press(FakeHost.escape)
            host.press(FakeHost.controlV)
            #expect(host.panel?.footer.contains("⇧↓") == true, "\(host.panel?.footer ?? "-")")
        }
    }

    @Test func nothingToShow() async {
        await inEnglish {
            let host = host([], clipboard: ClipboardContent.none)
            #expect(host.press(FakeHost.controlV))
            #expect(host.panel == nil && host.noticeAlone == host.composer.messages.nothingToPaste, "\(host.noticeAlone ?? "-")")
        }
    }

    @Test func controlVAsBefore() async {
        await inEnglish {
            let none = FakeHost(services: SessionServices(loadSettings: { Settings().config }))
            none.focus()
            #expect(!none.press(FakeHost.controlV) && none.panel == nil)
            let settings = Settings()
            settings.config.clipboardHistory = false
            let off = host(settings: settings)
            #expect(!off.press(FakeHost.controlV) && off.panel == nil && readsWithin(off.outputs[...]).isEmpty)
            let secure = host()
            secure.secure = true
            #expect(!secure.press(FakeHost.controlV) && secure.panel == nil && readsWithin(secure.outputs[...]).isEmpty)
            let pinyin = host()
            pinyin.type("ni")
            pinyin.press(FakeHost.controlV)
            #expect(texts(pinyin).allSatisfy { !["gamma", "beta", "alpha"].contains($0) } && readsWithin(pinyin.outputs[...]).isEmpty,
                    "pinyin being typed: not the history (\(texts(pinyin)))")
            let shifted = host()
            #expect(!shifted.press(KeyEvent(keyCode: 0x09, characters: "\u{16}", charactersIgnoringModifiers: "V", modifiers: [.control, .shift])))
            #expect(shifted.panel == nil, "⌃⇧V isn't ⌃V")
        }
    }

    @Test func controlVAsBeforeWhereThePanelIsNotAllowed() async {
        await inEnglish {
            let host = host()
            host.session.clipboardPanelAllowed = false
            #expect(!host.press(FakeHost.controlV) && host.panel == nil && readsWithin(host.outputs[...]).isEmpty)
            #expect(!host.outputs.contains(.rowsTookKey), "the key is the app's: nothing to keep from it")
            let command = self.host(clipboard: .text("from the clipboard"))
            pickImprove(command)
            command.session.clipboardPanelAllowed = false
            let before = command.outputs.count
            #expect(command.press(FakeHost.controlV))
            #expect(readsWithin(command.outputs[before...]).allSatisfy { $0 > 0 } && command.composer.draft == "@improve from the clipboard"
                    && !texts(command).contains("gamma"), "\(command.composer.draft)")
            host.session.clipboardPanelAllowed = true
            #expect(host.press(FakeHost.controlV) && texts(host) == ["gamma", "beta", "alpha"], "\(texts(host))")
        }
    }

    @Test func inACommandTheRowJoinsItsText() async {
        await inEnglish {
            let host = host(["second line\nmore", "first"])
            pickImprove(host)
            #expect(host.composer.draft == "@improve ")
            #expect(host.press(FakeHost.controlV) && texts(host) == ["second line", "first"], "\(texts(host))")
            host.press(FakeHost.shiftDown)
            #expect(host.press(FakeHost.enter))
            #expect(host.composer.draft == "@improve first second line more", "\(host.composer.draft)")
            #expect(host.document.isEmpty && host.panel?.rows.map(\.text) != ["second line", "first"])

            let one = self.host()
            pickImprove(one)
            one.press(FakeHost.controlV)
            one.press(FakeHost.down)
            one.press(FakeHost.enter)
            #expect(one.composer.draft == "@improve beta", "\(one.composer.draft)")

            let escaped = self.host()
            pickImprove(escaped)
            escaped.press(FakeHost.controlV)
            #expect(escaped.press(FakeHost.escape) && escaped.composer.draft == "@improve " && !texts(escaped).contains("gamma"))
        }
    }

    @Test func aNoteKeepsTheLines() async {
        await inEnglish {
            let host = host(["two\n", "one"])
            host.press(FakeHost.at)
            host.type("note")
            host.press(FakeHost.tab)
            #expect(host.composer.draftCommand?.kind == .note, "\(host.composer.draft)")
            host.press(FakeHost.controlV)
            host.press(FakeHost.shiftDown)
            host.press(FakeHost.enter)
            #expect(host.composer.draft.hasSuffix("one\ntwo"), "\(host.composer.draft.debugDescription)")
        }
    }

    @Test func inACommandControlVAgainIsTodays() async {
        await inEnglish {
            let host = host(clipboard: .text("from the clipboard"))
            pickImprove(host)
            host.press(FakeHost.controlV)
            let before = host.outputs.count
            #expect(host.press(FakeHost.controlV))
            #expect(readsWithin(host.outputs[before...]).allSatisfy { $0 > 0 } && host.composer.draft == "@improve from the clipboard",
                    "\(host.composer.draft)")
        }
    }

    @Test func inACommandNotAllowedIsTodays() async {
        await inEnglish {
            let host = host(clipboard: .text("copied"))
            host.clipboardHistoryState = .notAllowed
            pickImprove(host)
            let before = host.outputs.count
            #expect(host.press(FakeHost.controlV))
            #expect(readsWithin(host.outputs[before...]).allSatisfy { $0 > 0 } && host.composer.draft == "@improve copied", "\(host.composer.draft)")
        }
    }

    @Test func notAllowedShowsTheClipboardAndHowToKeepAHistory() async {
        await inEnglish {
            let host = host([], clipboard: .text("now"))
            host.clipboardHistoryState = .notAllowed
            host.press(FakeHost.controlV)
            #expect(texts(host) == ["now", "To keep a history, allow Paste from Other Apps"], "\(texts(host))")
            #expect(host.panel?.rows.last?.pickable == false)
            host.press(FakeHost.up)
            #expect(host.press(FakeHost.enter) && host.permissionOpened == 1 && host.document.isEmpty && host.panel == nil)
            let today = self.host([], clipboard: .text("now"))
            today.clipboardHistoryState = .notAllowed
            today.press(FakeHost.controlV)
            today.press(FakeHost.enter)
            #expect(today.document == "now")
        }
    }

    @Test func anImageIsTheFirstRow() async {
        await inEnglish {
            let host = host(clipboard: .image(Data([0x89, 0x50])))
            host.press(FakeHost.controlV)
            #expect(texts(host) == ["Image on the clipboard", "gamma", "beta", "alpha"] && host.panel?.highlighted == 0, "\(texts(host))")
            #expect(host.press(FakeHost.enter) && host.pasteKeysPassed == 1 && host.document.isEmpty && host.panel == nil)
            let without = self.host(clipboard: .image(Data([0x89, 0x50])))
            without.passesPasteKey = false
            without.press(FakeHost.controlV)
            #expect(without.panel?.rows.first?.comment == "on the clipboard already", "\(without.panel?.rows.first?.comment ?? "-")")
            #expect(without.press(FakeHost.enter) && without.pasteKeysPassed == 0 && without.panel == nil)
            let twice = self.host(clipboard: .image(Data([0x89, 0x50])))
            twice.press(FakeHost.controlV)
            #expect(twice.press(FakeHost.controlV) && twice.pasteKeysPassed == 1)
        }
    }

    @Test func inACommandTheImageIsTodays() async {
        await inEnglish {
            let host = host(clipboard: .image(Data([0x89, 0x50])))
            pickImprove(host)
            host.press(FakeHost.controlV)
            #expect(texts(host).first == "Image on the clipboard" && host.panel?.rows.first?.comment == "")
            let before = host.outputs.count
            host.press(FakeHost.enter)
            #expect(readsWithin(host.outputs[before...]).count == 1 && readsWithin(host.outputs[before...]).allSatisfy { $0 > 0 },
                    "\(Array(host.outputs[before...]))")
            #expect(host.pasteKeysPassed == 0)
        }
    }

    @Test func linesIntoATerminal() async {
        await inEnglish {
            let pastes = host(["echo one\necho two"], terminal: true) { $0.pastesInTerminal = { true } }
            pastes.press(FakeHost.controlV)
            pastes.press(FakeHost.enter)
            #expect(pastes.document == "echo one\necho two", "\(pastes.document.debugDescription)")
            let cannot = host(["echo one\necho two"], terminal: true) { $0.pastesInTerminal = { false } }
            cannot.press(FakeHost.controlV)
            cannot.press(FakeHost.enter)
            #expect(cannot.document == "echo one echo two", "\(cannot.document.debugDescription)")
        }
    }

    @Test func controlsIntoATerminal() async {
        await inEnglish {
            #expect(Composer.actsInTerminal("\tmake test") && Composer.actsInTerminal("exit\u{04}")
                    && Composer.actsInTerminal("a\u{2028}b") && !Composer.actsInTerminal("make test"))
            let pastes = host(["\tmake test"], terminal: true) { $0.pastesInTerminal = { true } }
            pastes.press(FakeHost.controlV)
            pastes.press(FakeHost.enter)
            #expect(pastes.document == "\tmake test", "\(pastes.document.debugDescription)")
            let cannot = host(["name\tvalue\u{04}"], terminal: true) { $0.pastesInTerminal = { false } }
            cannot.press(FakeHost.controlV)
            cannot.press(FakeHost.enter)
            #expect(cannot.document == "name value", "\(cannot.document.debugDescription)")
            let field = host(["name\tvalue"]) { $0.pastesInTerminal = { false } }
            field.press(FakeHost.controlV)
            field.press(FakeHost.enter)
            #expect(field.document == "name\tvalue", "\(field.document.debugDescription)")
        }
    }

    @Test func leavingTheFieldHidesIt() async {
        await inEnglish {
            let host = host()
            host.press(FakeHost.controlV)
            host.send(.blur)
            #expect(host.panel == nil)
            host.focus()
            #expect(host.press(FakeHost.enter) == false && host.document.isEmpty, "⏎ is the app's again")
        }
    }
}

extension ClipboardHistorySessionTests {
    @Test func secureInputBeforeTheRead() async {
        await inEnglish {
            let secure = Locked(initialState: false)
            let host = host { $0.secureInputActive = { secure.withLock { $0 } } }
            let asked = host.session.handle(.key(FakeHost.controlV, host.context)).outputs
            guard let id = asked.lazy.compactMap({ if case let .readClipboard(id) = $0 { id } else { nil } }).first else {
                Issue.record("the clipboard isn't asked for: \(asked)")
                return
            }
            secure.withLock { $0 = true }
            host.send(.clipboard(.text("hunter2"), id: id))
            #expect(host.panel == nil && host.document.isEmpty)
        }
    }
}

@Suite(.serialized, SuggestionsOneAtATime())
struct ClipboardHistoryInPlaceOfRowsTests {
    @Test func theHistoryTakesTheRowsPlace() async throws {
        try await withInterfaceLanguage("en") {
            let world = SuggestionsWorld()
            try world.github(items: SuggestionsScrollTests.issues(3), manifest: SuggestionsPlugins.githubManifest(query: false))
            let field = world.field()
            field.type("#7")
            #expect(field.settle { field.issuesShown == SuggestionsScrollTests.shown(1...3) }, "\(field.issuesShown)")
            field.host.clipboardHistory = [ClipboardHistoryItem(text: "copied text", copiedAt: Date())]
            field.host.clipboard = .text("copied text")
            field.host.keepClipboardHistory()
            #expect(field.press(FakeHost.controlV))
            #expect(field.host.panel?.rows.map(\.text) == ["copied text"] && field.issuesShown.isEmpty,
                    "\(field.host.panel?.rows.map(\.text) ?? [])")
            #expect(field.press(SuggestionKeys.enter))
            #expect(field.document == "#7copied text" && field.host.panel == nil, "\(field.document)")
        }
    }
}

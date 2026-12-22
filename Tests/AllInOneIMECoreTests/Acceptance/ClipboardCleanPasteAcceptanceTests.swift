import Foundation
import Testing
@testable import AllInOneIMECore
import AllInOneIMETestSupport

@Suite(.serialized, MacTerms())
struct ClipboardCleanPasteAcceptanceTests {
    static let markdown = "### 周报\n- **完成** 登录"
    static let markdownClean = "周报\n- 完成 登录"
    static let link = "https://a.com/p?id=3&utm_source=wx"
    static let linkClean = "https://a.com/p?id=3"
    static let spec = [markdown, link, "hello"]

    private func host(_ items: [String] = spec, config: Config = .default,
                      _ adjust: (inout SessionServices) -> Void = { _ in }) -> FakeHost {
        var services = SessionServices(loadSettings: { config })
        adjust(&services)
        let composer = Composer()
        composer.setInputMode(.english)
        let host = FakeHost(services: services, composer: composer)
        host.clipboardNow = Date(timeIntervalSince1970: 1_000_000)
        host.clipboardHistory = items.enumerated().map { index, text in
            ClipboardHistoryItem(text: text, copiedAt: host.clipboardNow.addingTimeInterval(-Double(index + 1) * 60))
        }
        host.clipboard = .text(items[0])
        host.keepClipboardHistory()
        host.focus()
        return host
    }

    private func opened(_ items: [String] = spec, config: Config = .default,
                        _ adjust: (inout SessionServices) -> Void = { _ in }) -> FakeHost {
        let host = host(items, config: config, adjust)
        #expect(host.press(FakeHost.controlV))
        return host
    }

    private func change(down: Bool, at time: Double, side: Key.Side = .left, extra: Modifiers = []) -> ModifierChange {
        let held: Modifiers = down ? [.option, Modifiers.side(side, of: .option)] : []
        return ModifierChange(key: .modifier(.option, side), modifiers: held.union(extra), timestamp: time)
    }

    @discardableResult
    private func tap(_ host: FakeHost, at time: Double = 1, held: Double = 0.1, side: Key.Side = .left) -> [Bool] {
        [host.modifiers(change(down: true, at: time, side: side)),
         host.modifiers(change(down: false, at: time + held, side: side))]
    }

    private func texts(_ host: FakeHost) -> [String] { host.panel?.rows.map(\.text) ?? [] }

    private func hints(_ host: FakeHost) -> [String] {
        host.panel?.footerHints.hints.map { "\($0.key) \($0.text)" } ?? []
    }

    private func english(_ body: () throws -> Void) async rethrows { try await withInterfaceLanguage("en", body) }

    private func unchanged(_ host: FakeHost, from before: PanelModel?, _ comment: Comment? = nil) {
        var now = host.panel
        now?.said = nil
        var was = before
        was?.said = nil
        #expect(now == was, comment)
    }

    @Test func nothingToCleanMeansNoHintAndTheTapDoesNothing() async {
        await english {
            let h = opened(["hello", "5*3*2", "https://a.com/?ref=abc"])
            let before = h.panel
            #expect(before?.footer.contains("⌥") == false, "\(before?.footer ?? "-")")
            #expect(tap(h) == [true, true])
            unchanged(h, from: before)
        }
    }

    @Test func aMarkdownRowPutsTheHintSecond() async {
        await english {
            let h = opened()
            let parts = h.panel?.footer.components(separatedBy: " · ") ?? []
            #expect(parts.prefix(3) == ["⏎ insert", "⌥ remove formatting", "↑↓ choose"], "\(parts)")
            #expect(hints(h).contains("⌥ remove formatting"), "\(hints(h))")
            #expect(texts(h) == ["### 周报", Self.link, "hello"], "originals on opening")
        }
    }

    @Test func theChosenTrackedLinkSaysRemoveTracking() async {
        await english {
            let h = opened()
            h.press(FakeHost.down)
            #expect(h.panel?.footer.contains("· ⌥ remove tracking ·") == true, "\(h.panel?.footer ?? "-")")
            h.press(FakeHost.down)
            #expect(h.panel?.footer.contains("· ⌥ remove formatting ·") == true,
                    "the chosen row has nothing: the first on the page that has: \(h.panel?.footer ?? "-")")
        }
    }

    @Test func aTapShowsTheCleanRowsInPlace() async {
        await english {
            let h = opened()
            let before = h.panel
            #expect(tap(h) == [true, true])
            let cleanOnly = opened([Self.markdownClean, Self.linkClean, "hello"])
            let rows = h.panel?.rows ?? []
            #expect(rows.map(\.text) == ["周报", Self.linkClean, "hello"], "\(texts(h))")
            #expect(rows.map(\.fullText) == cleanOnly.panel?.rows.map(\.fullText))
            #expect(rows.map(\.comment) == cleanOnly.panel?.rows.map(\.comment))
            #expect(h.panel?.highlighted == before?.highlighted && h.panel?.detail == before?.detail && rows.count == 3)
            #expect(h.panel?.footer.contains("· ⌥ show original ·") == true, "\(h.panel?.footer ?? "-")")
            #expect(h.document.isEmpty)
        }
    }

    @Test func twoTapsAreTheOriginalsAgain() async {
        await english {
            let h = opened()
            let before = h.panel
            tap(h, at: 1)
            #expect(texts(h) != ["### 周报", Self.link, "hello"])
            tap(h, at: 2, side: .right)
            unchanged(h, from: before)
            #expect(h.press(FakeHost.enter))
            #expect(h.document == Self.markdown)
        }
    }

    @Test func returnTabAndClickPutInWhatShows() async {
        await english {
            for how in ["return", "tab", "click"] {
                let h = opened()
                tap(h)
                switch how {
                case "return": h.press(FakeHost.enter)
                case "tab": h.press(FakeHost.tab)
                default: h.send(.pick(0))
                }
                #expect(h.document == Self.markdownClean, "\(how): \(h.document.debugDescription)")
                #expect(h.panel == nil)
            }
            let clicked = opened()
            tap(clicked)
            clicked.send(.pick(1))
            #expect(clicked.document == Self.linkClean)
            let original = opened()
            original.send(.pick(1))
            #expect(original.document == Self.link)
        }
    }

    @Test func severalRowsGoInCleanOldestFirst() async {
        await english {
            let h = opened()
            tap(h)
            h.press(FakeHost.shiftDown)
            #expect(h.panel?.rows.map(\.label) == ["✓", "✓", ""])
            h.press(FakeHost.enter)
            #expect(h.document == Self.linkClean + "\n" + Self.markdownClean, "\(h.document.debugDescription)")
        }
    }

    @Test func aMultiSelectionMadeBeforeTheTapStays() async {
        await english {
            let h = opened()
            h.press(FakeHost.shiftDown)
            tap(h)
            #expect(h.panel?.rows.map(\.label) == ["✓", "✓", ""] && h.panel?.highlighted == 1)
            #expect(texts(h).first == "周报")
        }
    }

    @Test func everyPageIsCleanAndKeepsTheWayBack() async {
        await english {
            let items = [Self.markdown] + (1...4).map { "memo \($0)" } + ["**six**", "memo 7", "memo 8"]
            let h = opened(items)
            tap(h)
            h.press(FakeHost.right)
            #expect(texts(h).contains("six"), "\(texts(h))")
            #expect(h.panel?.footer.contains("⌥ show original") == true, "\(h.panel?.footer ?? "-")")
            let plain = opened((1...5).map { "memo \($0)" } + ["**six**"])
            #expect(plain.panel?.footer.contains("⌥") == false, "nothing to clean on this page")
            tap(plain)
            #expect(plain.panel?.footer.contains("⌥") == false)
            plain.press(FakeHost.right)
            #expect(texts(plain).contains("**six**"), "the tap with nothing on the page switched nothing: \(texts(plain))")
        }
    }

    @Test func theFilterMatchesTheOriginalsAndStays() async {
        await english {
            let h = opened()
            h.type("utm")
            #expect(texts(h) == [Self.link])
            tap(h)
            #expect(texts(h) == [Self.linkClean])
            #expect(h.panel?.input?.text == "utm" && h.panel?.highlighted == 0)
            #expect(h.panel?.detail?.contains("1 match") == true)
        }
    }

    @Test func theSwitchIsNotRemembered() async {
        await english {
            let h = opened()
            tap(h)
            #expect(texts(h).first == "周报")
            h.press(FakeHost.escape)
            h.press(FakeHost.controlV)
            #expect(texts(h) == ["### 周报", Self.link, "hello"])
        }
    }

    @Test func theClipboardAndTheHistoryAreNeverChanged() async {
        await english {
            let h = opened()
            let (history, clipboard) = (h.clipboardHistory, h.clipboard)
            tap(h)
            #expect(texts(h).first == "周报")
            h.press(FakeHost.enter)
            #expect(h.clipboardHistory == history && h.clipboard == clipboard)
            h.press(FakeHost.controlV)
            #expect(texts(h).first == "### 周报")
        }
    }

    @Test func anActionKeySetToTapOptionDoesNotFireThere() async {
        await english {
            var config = Config.default
            config.actionKey = .optionTap
            let h = host(config: config)
            h.type("@improve hi")
            h.press(FakeHost.controlV)
            #expect(texts(h).first == "### 周报")
            let draft = h.composer.draft
            tap(h)
            #expect(h.composer.draft == draft && !h.composer.isLevelTwo)
            #expect(texts(h).first == "周报", "the panel stays, switched: \(texts(h))")
        }
    }

    @Test func inACommandTheCleanTextIsAppended() async {
        await english {
            let h = host(["**重点**"])
            h.type("@improve ")
            h.press(FakeHost.controlV)
            tap(h)
            h.press(FakeHost.enter)
            #expect(h.composer.draft == "@improve 重点", "\(h.composer.draft)")
        }
    }

    @Test func optionWithALetterIsNoTap() async {
        await english {
            let h = opened()
            h.appTypesKeys = true
            h.modifiers(change(down: true, at: 1))
            let handled = h.press(KeyEvent(keyCode: 0, characters: "å", charactersIgnoringModifiers: "a", modifiers: .option))
            h.modifiers(change(down: false, at: 1.1))
            #expect(!handled && h.panel == nil && h.document == "å", "\(h.document)")
            h.press(FakeHost.controlV)
            #expect(texts(h).first == "### 周报")
        }
    }

    @Test func aHoldAClickOrAnotherModifierIsNoTap() async {
        await english {
            let held = opened()
            let before = held.panel
            tap(held, held: 0.6)
            unchanged(held, from: before, "held over 0.5 s")

            let clicked = opened { $0.pointerUsedWithin = { _ in true } }
            let untouched = clicked.panel
            tap(clicked)
            unchanged(clicked, from: untouched, "a pointer press between")

            let shifted = opened()
            let same = shifted.panel
            shifted.modifiers(change(down: true, at: 1, extra: .shift))
            shifted.modifiers(change(down: false, at: 1.1, extra: .shift))
            unchanged(shifted, from: same, "⌥⇧")

            let both = opened()
            let two = both.panel
            both.modifiers(change(down: true, at: 1, side: .left))
            both.modifiers(change(down: true, at: 1.02, side: .right, extra: [.option, Modifiers.side(.left, of: .option)]))
            both.modifiers(change(down: false, at: 1.1, side: .right, extra: [.option, Modifiers.side(.left, of: .option)]))
            both.modifiers(change(down: false, at: 1.12, side: .left))
            unchanged(both, from: two, "both ⌥ keys")

            tap(held, at: 5)
            #expect(texts(held).first == "周报", "a real tap still works after them")
        }
    }

    @Test func optionDownBeforeThePanelShowsIsNoTap() async {
        await english {
            let h = host()
            h.modifiers(change(down: true, at: 1))
            h.press(FakeHost.controlV)
            h.modifiers(change(down: false, at: 1.1))
            #expect(texts(h) == ["### 周报", Self.link, "hello"])
            tap(h, at: 2)
            #expect(texts(h).first == "周报")
        }
    }

    @Test func inASecureFieldTheChangeIsNotTaken() async {
        await english {
            let h = opened()
            let before = h.panel
            h.secure = true
            #expect(tap(h) == [false, false])
            unchanged(h, from: before)
        }
    }

    @Test func withKeyHintsOffTheTapStillSwitches() async {
        await english {
            var config = Config.default
            config.keyHints = false
            let h = opened(config: config)
            #expect(h.panel?.footer.contains("⌥") != true)
            tap(h)
            #expect(texts(h).first == "周报" && h.panel?.footer.contains("⌥") != true)
        }
    }

    @Test func theFirstPanelKeepsThePrivacyNoteUntilATap() async {
        await english {
            let h = host()
            h.firstClipboardPanel = true
            h.press(FakeHost.controlV)
            #expect(h.panel?.footer.hasPrefix("Kept on this Mac only") == true && h.panel?.footer.contains("⌥") == false,
                    "\(h.panel?.footer ?? "-")")
            tap(h)
            #expect(texts(h).first == "周报")
            #expect(h.panel?.footer.contains("⌥ show original") == true, "\(h.panel?.footer ?? "-")")
        }
    }

    @Test func voiceOverSaysWhichTextShows() async {
        await english {
            let h = opened()
            let first = h.panel ?? PanelModel(rows: [])
            tap(h, at: 1)
            let clean = h.panel ?? PanelModel(rows: [])
            #expect(clean.saidNow(after: first) == "Text without formatting")
            h.press(FakeHost.down)
            let moved = h.panel ?? PanelModel(rows: [])
            #expect(moved.saidNow(after: clean) == nil, "↑↓ say the row only")
            tap(h, at: 2)
            let original = h.panel ?? PanelModel(rows: [])
            #expect(original.saidNow(after: moved) == "Original")

            let linked = opened()
            linked.press(FakeHost.down)
            let before = linked.panel ?? PanelModel(rows: [])
            tap(linked)
            #expect(linked.panel?.saidNow(after: before) == "Link without tracking")
        }
    }

    @Test(arguments: ["zh-Hant", "de", "es", "fr", "ja", "ko", "pt-BR"])
    func theHintIsTranslated(_ language: String) throws {
        let tables = try SettingsFromPanelAcceptanceTests.catalogTables()
        for key in ["%@ remove formatting", "%@ show original"] {
            let text = try #require(tables[language]?[key])
            #expect(text.hasPrefix("%@ ") && text != key, "\(text)")
        }
    }

    @Test(arguments: ["zh-Hans", "en", "zh-Hant", "de", "es", "fr", "ja", "ko", "pt-BR"])
    func theHintIsThereInEveryInterfaceLanguage(_ language: String) async {
        await withInterfaceLanguage(language) {
            let h = opened()
            let parts = h.panel?.footer.components(separatedBy: " · ") ?? []
            let hint = parts.count > 1 ? parts[1] : ""
            #expect(hint.hasPrefix("⌥ "), "\(parts)")
            if language == "zh-Hans" { #expect(hint == "⌥ 去掉格式") }
            tap(h)
            let back = h.panel?.footer.components(separatedBy: " · ") ?? []
            let shown = back.count > 1 ? back[1] : ""
            #expect(shown.hasPrefix("⌥ ") && shown != hint, "\(back)")
            if language == "zh-Hans" { #expect(shown == "⌥ 显示原文") }
        }
    }
}

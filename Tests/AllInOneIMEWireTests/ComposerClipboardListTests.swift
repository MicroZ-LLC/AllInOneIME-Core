import AllInOneIMECore
@testable import AllInOneIMEWire
import Foundation
import Testing

struct ComposerClipboardListTests {
    enum Refusal: CaseIterable { case secureField, untrustedPeer, background, hostSaysNo, settingOff }

    @Test func controlVAsksTheHostAndShowsTheList() {
        let app = ClipboardApp()
        #expect(app.controlV() && app.host.asked.count == 1 && !app.session.clipboardShown)
        app.answer("copied just now")
        #expect(app.session.clipboardShown && app.host.panelShown && app.outputs == [.panel(shown: true)], "\(app.outputs)")
        #expect(app.session.input.shownPanel()?.rows.compactMap(\.fullText) == ["copied just now", "gamma", "beta"])
    }

    @Test(arguments: [("v", [.control, .rightControl], true), ("V", [.control, .leftControl, .capsLock], true),
                      ("v", [.control, .leftControl, .shift, .leftShift], false), ("v", [.control, .leftControl, .option, .leftOption], false),
                      ("v", [.command, .leftCommand], false), ("v", [], false), ("c", [.control, .leftControl], false)] as [(String, Modifiers, Bool)])
    func onlyVWithControlAloneOpensTheList(letter: String, modifiers: Modifiers, opens: Bool) {
        let app = ClipboardApp()
        app.press(WireKey(vk: letter == "c" ? 0x43 : 0x56, scan: 0x2F, text: modifiers.isEmpty ? letter : "",
                          textIgnoringModifiers: letter, modifiers: modifiers))
        #expect(app.host.asked.count == (opens ? 1 : 0))
    }

    @Test(arguments: Refusal.allCases)
    func whereTheListIsNotOfferedTheKeyGoesToTheApp(refusal: Refusal) {
        let peer = refusal == .untrustedPeer ? WirePeer(integrity: .low) : .trustedClient
        let app = ClipboardApp(secure: refusal == .secureField, peer: peer, on: refusal != .settingOff)
        app.host.foreground = refusal != .background
        app.host.offers = refusal != .hostSaysNo
        #expect(!app.controlV() && app.host.asked.isEmpty)
        #expect(!app.session.clipboardShown && !app.host.panelShown && app.outputs.isEmpty, "\(app.outputs)")
    }

    @Test(arguments: [(0, true, []), (0, false, ["gamma"]), (1, true, ["beta"])] as [(Int, Bool, [String])], [false, true])
    func aChosenTextGoesInAndTheClipboardsOwnIsPasted(choice: (row: Int, appPastes: Bool, committed: [String]), byKey: Bool) {
        let app = ClipboardApp()
        app.host.takesPaste = choice.appPastes
        #expect(app.open())
        if byKey {
            for _ in 0..<choice.row { app.press(WireKey(vk: 0x28, scan: 0x50, extended: true)) }
            #expect(app.enter())
        } else {
            app.session.choose(row: choice.row)
        }
        #expect(app.commits == choice.committed && app.host.pastesPressed == (choice.row == 0 ? 1 : 0), "\(app.outputs)")
        #expect(!app.session.clipboardShown && !app.host.panelShown && app.outputs.contains(.panel(shown: false)))
    }

    @Test(arguments: [8, nil] as [UInt32?])
    func theClipboardsOwnTextGoesInAsShownWhenAnotherProgramChangedTheClipboard(version: UInt32?) {
        let app = ClipboardApp()
        #expect(app.open())
        app.host.version = version
        app.session.choose(row: 0)
        #expect(app.commits == ["gamma"] && app.host.pastesPressed == 0, "\(app.outputs)")
    }

    @Test func aChangeWhileTheClipboardIsReadCountsToo() {
        let app = ClipboardApp()
        #expect(app.controlV())
        app.host.version = 8
        app.answer("gamma")
        app.session.choose(row: 0)
        #expect(app.commits == ["gamma"] && app.host.pastesPressed == 0, "\(app.outputs)")
    }

    @Test(arguments: ["pick", "hide", "blur", "late", "long"])
    func whatIsOnTheClipboardIsKeptOnlyWhileTheListIsShown(how: String) {
        let app = ClipboardApp()
        #expect(app.controlV())
        if how == "late" { _ = app.session.blur() }
        app.answer(how == "long" ? String(repeating: "a", count: ClipboardHistoryItem.maxLength + 1) : "gamma")
        #expect(app.session.pasting.text == (how == "late" || how == "long" ? nil : "gamma"))
        switch how {
        case "pick": app.session.choose(row: 0)
        case "hide": app.press(WireKey(vk: 0x1B, scan: 0x01, text: "\u{1B}"))
        default: _ = app.session.blur()
        }
        #expect(!app.session.clipboardShown && app.session.pasting.text == nil && app.session.pasting.version == nil)
        #expect(app.session.pasting.asked == nil)
    }

    @Test func theListOpensAgainOnlyWhereItMayOpen() throws {
        let app = ClipboardApp()
        #expect(app.controlV())
        app.session.clipboardRead(.image(Data()), id: try #require(app.host.asked.last))
        (app.host.version, app.host.offers) = (8, false)
        app.session.choose(row: 0)
        #expect(app.host.asked.count == 1 && !app.session.clipboardShown && app.host.pastesPressed == 0 && app.commits.isEmpty)
    }

    @Test(arguments: ["stays", "left", "another field", "password"])
    func aKeptImageIsPastedOnlyWhereItWasChosen(focus: String) throws {
        let app = ClipboardApp()
        #expect(app.open())
        app.session.choose(row: 2)
        #expect(app.host.images == ["abc123"] && app.host.pastesPressed == 0)
        switch focus {
        case "left": _ = app.session.blur()
        case "another field": app.outputsOf { $0.focus(serial: 2, field: nil) }
        case "password": app.outputsOf { $0.focus(serial: 1, field: WireField(app: "win:notepad.exe", process: "notepad.exe", secure: true, scopes: [0], layout: "00000409")) }
        default: break
        }
        app.session.pasteImageNow(try #require(app.host.imagePastes.last))
        #expect(app.host.pastesPressed == (focus == "stays" ? 1 : 0))
    }

    @Test func ofTwoImagesChosenInTwoFieldsOnlyTheSecondIsPasted() throws {
        let app = ClipboardApp()
        #expect(app.open())
        app.session.choose(row: 2)
        app.outputsOf { $0.focus(serial: 2, field: nil) }
        #expect(app.open())
        app.session.choose(row: 2)
        try #require(app.host.imagePastes.count == 2)
        app.session.pasteImageNow(app.host.imagePastes[0])
        #expect(app.host.pastesPressed == 0)
        app.session.pasteImageNow(app.host.imagePastes[1])
        #expect(app.host.pastesPressed == 1)
    }

    @Test func aFieldThatWasLeftLeavesNoneOfItsTextBehind() {
        let app = ClipboardApp()
        app.type("a", context: WireContext(sel: [5, 5], before: "Dear ", after: "all"))
        #expect(app.session.context?.before == "Dear ")
        _ = app.session.blur()
        #expect(app.session.context == nil)
    }

    @Test(arguments: [false, true])
    func theClipboardsOwnImageIsPastedOnlyWhileItIsThere(changed: Bool) throws {
        let app = ClipboardApp()
        #expect(app.controlV())
        app.session.clipboardRead(.image(Data()), id: try #require(app.host.asked.last))
        #expect(app.session.clipboardShown)
        if changed { app.host.version = 8 }
        app.session.choose(row: 0)
        #expect(app.commits.isEmpty && app.host.pastesPressed == (changed ? 0 : 1), "\(app.outputs)")
        #expect(app.host.asked.count == (changed ? 2 : 1), "the list opens again with what is there now")
        guard changed else { return }
        app.session.clipboardRead(.image(Data()), id: try #require(app.host.asked.last))
        app.session.choose(row: 0)
        #expect(app.commits.isEmpty && app.host.pastesPressed == 1 && !app.session.clipboardShown, "\(app.outputs)")
    }

    @Test(arguments: [false, true])
    func aCommandTakesTheClipboardsOwnImageOnlyWhileItIsThere(changed: Bool) throws {
        let app = ClipboardApp()
        app.type("@improve ")
        #expect(app.controlV())
        app.session.clipboardRead(.image(Data()), id: try #require(app.host.asked.last))
        #expect(app.session.clipboardShown)
        if changed { app.host.version = 8 }
        app.session.choose(row: 0)
        let reads = app.host.effects.filter { ComposerSession.kind(of: $0) == "readClipboard" }.count
        #expect(reads == (changed ? 0 : 1) && app.host.pastesPressed == 0 && app.commits.isEmpty, "\(app.host.effects)")
        #expect(app.host.asked.count == (changed ? 2 : 1))
    }

    @Test(arguments: [false, true])
    func thePasteKeyPressedForTheAppDoesNotOpenTheListAgain(forAnImage: Bool) throws {
        let app = ClipboardApp()
        #expect(app.open())
        app.session.choose(row: forAnImage ? 2 : 0)
        if forAnImage { app.session.pasteImageNow(try #require(app.host.imagePastes.last)) }
        #expect(app.host.pastesPressed == 1 && !app.controlV() && app.host.asked.count == 1 && !app.session.clipboardShown)
        #expect(app.controlV() && app.host.asked.count == 2, "the next one is the person's")
    }

    @Test(arguments: [false, true], [false, true])
    func controlVAgainPastesOnceAndClosesTheList(runsText: Bool, pastesWithItsOwnKey: Bool) {
        let app = ClipboardApp()
        (app.host.runsText, app.host.pastesWithItsOwnKey) = (runsText, pastesWithItsOwnKey)
        #expect(app.open())
        let handled = app.controlV()
        #expect(app.host.pastesPressed == (pastesWithItsOwnKey ? 1 : 0) && handled == pastesWithItsOwnKey, "the key itself, or the app's own")
        #expect(app.commits.isEmpty && !app.session.clipboardShown && !app.host.panelShown)
    }

    @Test(arguments: [("echo one\necho two", "echo one echo two"), ("echo one\r\n\r\necho two\r\n", "echo one echo two"),
                      ("echo one\u{2028}echo two", "echo one echo two"), ("make test\n", "make test"), ("make test", "make test")], [0, 1])
    func whereTypingRunsCommandsATextGoesInAsOneLine(text: (copied: String, line: String), row: Int) {
        let app = ClipboardApp(row == 0 ? [text.copied, "beta"] : ["gamma", text.copied])
        app.host.runsText = true
        #expect(app.open(clipboard: row == 0 ? text.copied : "gamma"))
        app.session.choose(row: row)
        #expect(app.commits == [text.line] && app.host.pastesPressed == 0, "\(app.commits)")
        let elsewhere = ClipboardApp(["gamma", text.copied])
        #expect(elsewhere.open())
        elsewhere.session.choose(row: 1)
        #expect(elsewhere.commits == [text.copied], "\(elsewhere.commits)")
    }

    @Test(arguments: ["WindowsTerminal.exe", "notepad.exe"],
          [.commit("ls\nrm notes\n"), .commitAfterKey("ls\nrm notes\n"),
           .replaceSelection("ls\nrm notes\n", Composer.Selection(text: "x", range: nil))] as [Composer.Effect])
    func aCommandsResultRunsNothingInATerminal(process: String, effect: Composer.Effect) {
        let session = ClipboardApp.session(TestHost(), process: process)
        var pushed: [Output] = []
        session.pushOutputs = { pushed += $0 }
        _ = session.focus(serial: 1, field: nil)
        session.feed { _ in [effect] }
        let texts = pushed.compactMap { if case let .commit(text, _, _, _) = $0 { text } else { nil } }
        #expect(texts == [process == "notepad.exe" ? "ls\nrm notes\n" : "ls rm notes"], "\(pushed)")
    }

    @Test func aChosenImageIsTheHostsToPaste() {
        let app = ClipboardApp()
        #expect(app.open())
        app.session.choose(row: 2)
        #expect(app.host.images == ["abc123"] && app.host.imagesForCommand.isEmpty && app.commits.isEmpty)
        #expect(!app.session.clipboardShown && !app.host.panelShown)
    }

    @Test func aCommandGetsTheChosenImage() async throws {
        let app = ClipboardApp()
        let file = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString + ".png")
        try Data([0x89, 0x50, 0x4E, 0x47]).write(to: file)
        defer { try? FileManager.default.removeItem(at: file) }
        app.host.imageFile = file
        app.type("@improve ")
        #expect(app.open())
        app.session.choose(row: 2)
        app.session.told(try #require(await app.answers.image()))
        #expect(app.host.images.isEmpty && app.host.imagesForCommand == ["abc123"] && app.commits.isEmpty)
        #expect(app.host.effects.contains { ComposerSession.kind(of: $0) == "recognizeText" }, "\(app.host.effects)")
    }

    @Test func inACommandTheListCarriesTheCommandsPanel() throws {
        let alone = ClipboardApp(), app = ClipboardApp()
        #expect(alone.open() && alone.session.input.shownPanel()?.commandPanel == nil)
        app.type("@improve ")
        #expect(app.open())
        let command = try #require(app.session.input.shownPanel()?.commandPanel)
        #expect(command.input != nil && command.highlighted == nil && command.footerHints.hints.isEmpty, "\(command)")
    }

    @Test func aCommandGetsTheChosenTextAndControlVAgainPastesIntoIt() {
        let app = ClipboardApp()
        app.type("@improve ")
        #expect(app.open() && app.host.panelShown)
        app.session.choose(row: 1)
        #expect(app.session.composer.draft == "@improve beta" && app.commits.isEmpty && app.host.pastesPressed == 0, "\(app.session.composer.draft)")
        #expect(app.host.panelShown && !app.session.clipboardShown, "the command's own panel is back")
        #expect(app.open() && app.controlV() && !app.session.clipboardShown)
        #expect(app.host.effects.contains { ComposerSession.kind(of: $0) == "readClipboard" } && app.host.pastesPressed == 0, "\(app.host.effects)")
    }

    @Test(arguments: [false, true])
    func leavingTheFieldClosesTheListAndTellsTheHost(beforeItIsShown: Bool) {
        let app = ClipboardApp()
        #expect(beforeItIsShown ? app.controlV() : app.open())
        let last = app.session.blur()
        #expect(app.host.fieldsLeft == 1 && !app.session.clipboardShown && !app.host.panelShown)
        #expect(last == (beforeItIsShown ? [] : [.panel(shown: false)]), "\(last)")
        let before = app.outputs
        app.answer("gamma")
        app.session.choose(row: 0)
        #expect(!app.session.clipboardShown && !app.host.panelShown && app.outputs == before && app.host.pastesPressed == 0)
    }

    @Test func aFieldThatTurnsSecureHasNoList() {
        let app = ClipboardApp()
        #expect(app.open())
        app.focus(WireField(app: "win:notepad.exe", process: "notepad.exe", secure: true, scopes: [31], layout: "00000409"))
        #expect(!app.session.clipboardShown && !app.host.panelShown)
        app.session.choose(row: 1)
        #expect(app.commits.isEmpty, "\(app.commits)")
    }

    @Test(arguments: ["timeout", "terminated"])
    func aListWhoseCompositionEndedTakesNoKeysUnseen(reason: String) {
        let app = ClipboardApp()
        #expect(app.open())
        _ = app.session.endComposition(reason: reason)
        let seen = app.host.panelShown
        #expect(app.session.clipboardShown == seen && app.enter() == seen, "Return is the app's where no list is seen: \(app.outputs)")
    }

    @Test(arguments: [true, false])
    func aCommandGetsTheSelectedTextOnlyWhereTheHostUsesIt(used: Bool) {
        let app = ClipboardApp()
        app.host.config.useSelection = used
        app.type("@", context: WireContext(sel: [0, 8], before: "", selText: "selected"))
        #expect(app.session.composer.draft == "@" && app.session.composer.selection?.text == (used ? "selected" : nil))
    }

    @Test func aKeyPressedAheadOfTheListKeepsTheSpacesOfOneLine() async throws {
        let long = String(repeating: "long text ", count: 1_000)
        let app = ClipboardApp([long, "  memo   one "], process: "windowsterminal.exe")
        #expect(app.open(clipboard: long))
        app.type("memo")
        #expect(app.enter())
        app.type("h")
        try #require(app.commits.isEmpty)
        app.session.told(try #require(await app.answers.found("memo")))
        #expect(app.commits == ["  memo   one ", "h"])
    }
}

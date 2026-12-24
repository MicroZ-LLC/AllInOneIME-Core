import Testing
@testable import AllInOneIMECore

extension ComposerTests {
    func pc(_ key: Key, _ usage: UInt16, _ characters: String = "", _ modifiers: Modifiers = []) -> KeyEvent {
        KeyEvent(key: key, usage: usage, characters: characters, modifiers: modifiers)
    }

    func pcArrow(_ arrow: Key.Arrow, _ modifiers: Modifiers = []) -> KeyEvent {
        pc(.arrow(arrow), [.left: 0x50, .right: 0x4F, .up: 0x52, .down: 0x51][arrow]!, "", modifiers)
    }

    @Test func aWordAtATimeAndTheEdgesAreTheRoles() {
        let (c, _) = improveDraft(key: .enter, english: true)
        c.modifierRoles = .windows
        type("hello big world", c)
        _ = c.handleKeyDown(pcArrow(.left, .control))
        #expect(c.markedCursor == "improve › hello big ".count)
        #expect(c.handleKeyDown(pcArrow(.left, .control)).handled)
        #expect(c.markedCursor == "improve › hello ".count)
        _ = c.handleKeyDown(pc(.home, 0x4A))
        #expect(c.markedCursor == "improve › ".count)
        _ = c.handleKeyDown(pcArrow(.right, .control))
        #expect(c.markedCursor == "improve › hello".count)
        _ = c.handleKeyDown(pc(.end, 0x4D))
        #expect(c.markedCursor == c.markedText.count)
        _ = c.handleKeyDown(pcArrow(.left, .option))
        #expect(c.markedCursor == c.markedText.count - 1)
        c.modifierRoles = .mac
        _ = c.handleKeyDown(arrow(VirtualKey.right))
        _ = c.handleKeyDown(arrow(VirtualKey.left, .control))
        #expect(c.markedCursor == c.markedText.count - 1)
        _ = c.handleKeyDown(arrow(VirtualKey.left, .option))
        #expect(c.markedCursor == "improve › hello big ".count)
        _ = c.handleKeyDown(arrow(VirtualKey.left, .command))
        #expect(c.markedCursor == "improve › ".count)
        #expect(c.draft == "@improve hello big world")
    }

    @Test func copyAndPasteAreThePrimaryModifiers() {
        let (c, _) = translating()
        c.modifierRoles = .windows
        _ = c.receive(final, isFinal: true, id: 1)
        #expect(c.handleKeyDown(pc(.character, 0x06, "c", .control)) == .consumed([.copy("Hi there."), .notice("已复制")]))
        #expect(c.handleKeyDown(pc(.character, 0x06, "c", .command)).effects.first != .copy("Hi there."))

        func asksForTheClipboard(_ c: Composer, _ event: KeyEvent) -> Bool {
            c.handleKeyDown(event).effects.contains { if case .readClipboard = $0 { true } else { false } }
        }
        let ctrlV = pc(.character, 0x19, "v", .control)
        let (w, _) = improveDraft(key: .enter)
        w.modifierRoles = .windows
        #expect(asksForTheClipboard(w, ctrlV))
        let (m, _) = improveDraft(key: .enter)
        m.pastesIntoDraft = false
        #expect(asksForTheClipboard(m, KeyEvent(keyCode: 0x09, characters: "v", modifiers: .control)))
        let (m2, _) = improveDraft(key: .enter)
        m2.pastesIntoDraft = false
        #expect(asksForTheClipboard(m2, pasteKey))
        let (n, _) = improveDraft(key: .enter)
        n.pastesIntoDraft = false
        n.modifierRoles = .windows
        #expect(asksForTheClipboard(n, ctrlV))
    }

    @Test func theActionKeysModifierIsTheRoles() {
        let (c, _) = improveDraft(key: .optionSpace)
        c.modifierRoles = .windows
        type("nihao", c)
        #expect(!startsConversion(c.handleKeyDown(pc(.space, 0x2C, " ", .option)).effects))
        #expect(startsConversion(c.handleKeyDown(pc(.space, 0x2C, " ", .control)).effects))

        func change(_ c: Composer, _ kind: Key.ModifierKind, _ side: Key.Side, down: Bool, at time: Double) -> [Composer.Effect] {
            c.handleFlagsChanged(key: .modifier(kind, side), modifiers: down ? [Modifiers.kind(kind), Modifiers.side(side, of: kind)] : [],
                                 timestamp: time)
        }
        let (t, _) = improveDraft(key: .optionTap)
        t.modifierRoles = .windows
        type("nihao", t)
        _ = change(t, .option, .left, down: true, at: 1)
        #expect(!startsConversion(change(t, .option, .left, down: false, at: 1.1)))
        _ = change(t, .control, .left, down: true, at: 2)
        #expect(startsConversion(change(t, .control, .left, down: false, at: 2.1)))

        let (v, _) = composer()
        v.modifierRoles = .windows
        #expect(change(v, .option, .right, down: true, at: 1).isEmpty)
        _ = change(v, .option, .right, down: false, at: 1.1)
        #expect(change(v, .control, .right, down: true, at: 2) == [.armVoice(delay: Composer.voiceArmDelay)])
    }

    @Test func theRightCtrlDictatesOnWindows() {
        func ctrl(_ c: Composer, _ side: Key.Side, _ modifiers: Modifiers) -> [Composer.Effect] {
            c.handleFlagsChanged(key: .modifier(.control, side), modifiers: modifiers, timestamp: 0)
        }
        let (c, _) = composer()
        c.modifierRoles = .windows
        #expect(c.handleFlagsChanged(key: .function, modifiers: .function, timestamp: 0).isEmpty && c.voiceHoldElapsed().isEmpty)
        #expect(ctrl(c, .right, [.control, .rightControl]) == [.armVoice(delay: Composer.voiceArmDelay)])
        #expect(c.voiceHoldElapsed().last == .startVoice(id: 1, language: .chinese))
        #expect(ctrl(c, .left, [.control, .leftControl, .rightControl]).isEmpty)
        #expect(ctrl(c, .right, [.control, .leftControl]) == [.stopVoice(id: 1), .showPanel])
        let (d, _) = composer()
        d.modifierRoles = .windows
        _ = ctrl(d, .right, .control)
        _ = d.voiceHoldElapsed()
        #expect(ctrl(d, .right, []) == [.stopVoice(id: 1), .showPanel])
        let (t, _) = composer()
        (t.modifierRoles, t.messages) = (.windows, .make(language: "zh-Hans", terms: .windows))
        _ = ctrl(t, .right, [.control, .rightControl])
        #expect(ctrl(t, .right, []) == [.notice("按住右 Ctrl 说话")])
        let (e, _) = improveDraft(key: .enter)
        e.modifierRoles = .windows
        _ = ctrl(e, .right, [.control, .rightControl])
        _ = e.voiceHoldElapsed()
        #expect(e.handleKeyDown(pc(.enter, 0x28, "\r", .control)) == .consumed([.stopVoice(id: 1), .showPanel]) && e.actsAfterVoice)
    }

    @Test func altGrTypesText() {
        let altGr = WindowsKeyCodes.markingAltGraph([.control, .option], rightAltDown: true)
        #expect(altGr == [.control, .option, .altGraph])
        #expect(WindowsKeyCodes.markingAltGraph([.control, .option], rightAltDown: false) == [.control, .option])
        #expect(WindowsKeyCodes.markingAltGraph(.option, rightAltDown: true) == .option)
        let (c, _) = composer()
        c.modifierRoles = .windows
        let at = pc(.character, 0x14, "@", altGr)
        #expect(at.modifiers.isEmpty && at.printableText == "@")
        _ = c.handleKeyDown(at)
        #expect(c.draft == "@")
        let (d, _) = improveDraft(key: .enter, english: true)
        d.modifierRoles = .windows
        _ = d.handleKeyDown(pc(.character, 0x04, "ą", altGr))
        let capital = pc(.character, 0x04, "Ą", altGr.union(.shift))
        #expect(capital.modifiers == .shift)
        _ = d.handleKeyDown(capital)
        #expect(d.draft == "@improve ąĄ")
        #expect(pc(.character, 0x14, "", altGr).modifiers == [.control, .option])
        #expect(pc(.enter, 0x28, "\r", altGr).modifiers == [.control, .option])
        #expect(pc(.character, 0x14, "q", [.control, .option]).printableText == nil)
    }

    @Test func windowsOwnShiftIsNoTap() {
        typealias Change = (scanCode: UInt8, extended: Bool, down: Bool)
        let numLockSeven: [Change] = [(0x2A, false, true), (0x2A, true, false), (0x2A, true, true), (0x2A, false, false)]
        #expect(WindowsKeyCodes.isFakeShift(scanCode: 0x2A, extended: true) && WindowsKeyCodes.isFakeShift(scanCode: 0x36, extended: true))
        #expect(!WindowsKeyCodes.isFakeShift(scanCode: 0x2A, extended: false) && !WindowsKeyCodes.isFakeShift(scanCode: 0x36, extended: false))
        #expect(WindowsKeyCodes.key(virtualKey: 0x10, usage: WindowsKeyCodes.usage(scanCode: 0x2A, extended: true)) == .other)

        func language(after changes: [Change], drops: Bool) -> Language {
            let c = Composer(engine: FakeEngine(), actionKey: .enter)
            c.modifierRoles = .windows
            var time = 1.0
            for (i, change) in changes.enumerated() {
                if i == 2 { _ = c.handleKeyDown(pc(.home, 0x4A)) }
                guard !drops || !WindowsKeyCodes.isFakeShift(scanCode: change.scanCode, extended: change.extended) else { continue }
                let usage = WindowsKeyCodes.usage(scanCode: change.scanCode, extended: change.extended)
                let key = WindowsKeyCodes.key(virtualKey: 0x10, usage: usage)
                _ = c.handleFlagsChanged(key: key, modifiers: change.down ? [.shift, .leftShift] : [], timestamp: time)
                time += 0.05
            }
            return c.inputLanguage
        }
        let start = Composer(engine: FakeEngine(), actionKey: .enter).inputLanguage
        #expect(language(after: numLockSeven, drops: true) == start)
        #expect(language(after: numLockSeven, drops: false) == start)
        #expect(language(after: [(0x2A, false, true), (0x2A, false, false)], drops: true) != start)
    }

    @Test func theMacsRolesAreTheMacsKeys() {
        let mac = ModifierRoles.mac
        #expect(mac.primary == .command && mac.word == .option && mac.lineEdge == .command && mac.pasteAnywhere == .control)
        #expect(mac.voiceHold == MacKeyCodes.key(VirtualKey.function) && mac.actionTap == .option)
        #expect(mac.shapeCodeTap.key == MacKeyCodes.key(VirtualKey.rightOption))
        let windows = ModifierRoles.windows
        #expect(windows.voiceHold == WindowsKeyCodes.key(virtualKey: 0xA3, usage: 0xE4))
        #expect(windows.shapeCodeTap.key == windows.voiceHold)
        #expect(windows.lineEdge == nil && windows.pasteAnywhere == nil)
        #expect(Composer(engine: FakeEngine(), actionKey: .enter).modifierRoles == mac)
    }
}

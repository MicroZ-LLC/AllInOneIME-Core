import Foundation
import Testing
@testable import AllInOneIMECore

extension ComposerTests {
    var commandC: KeyEvent { KeyEvent(keyCode: 0x08, characters: "c", modifiers: .command) }

    func command(_ letters: String, key: ActionKey = .enter) -> Composer {
        let (c, _) = composer(key: key)
        _ = c.handleKeyDown(at)
        type(letters, c)
        _ = c.handleKeyDown(tab)
        return c
    }

    var tomorrow3pm: ReminderDraft {
        ReminderDraft(title: "给张三打电话", due: DateComponents(year: 2026, month: 10, day: 10, hour: 15, minute: 0), hasTime: true)
    }

    func confirming(_ reminder: ReminderDraft, key: ActionKey = .enter) -> Composer {
        let c = command("rem", key: key)
        type("nihao", c)
        switch key {
        case .enter: _ = [c.handleKeyDown(spaceKey), c.handleKeyDown(enterKey)]
        case .space: _ = [c.handleKeyDown(spaceKey), c.handleKeyDown(spaceKey)]
        case .optionSpace: _ = c.handleKeyDown(optionSpace)
        case .optionTap: _ = tapOption(c)
        case let .shortcut(shortcut): _ = c.handleKeyDown(KeyEvent(keyCode: shortcut.keyCode, characters: "", modifiers: shortcut.modifiers))
        }
        _ = c.receiveReminder(reminder, id: 1)
        return c
    }

    @Test func theyAreOfferedOnceTheirLettersAreTyped() {
        let all = palette().0
        #expect(Array(all.paletteVisible) == [.improve, .translate, .question, .agent, .open])
        #expect(all.paletteMatches.contains(.note) && all.paletteMatches.contains(.reminder))
        #expect(palette("n").0.paletteMatches == [.note, .translate, .question, .agent, .open, .reminder, .settings])
        #expect(palette("no").0.paletteMatches == [.note])
        #expect(palette("rem").0.paletteMatches == [.reminder])
        #expect(palette("r").0.paletteMatches == [.reply, .reminder, .reportIssue, .improve, .translate])
        #expect(command("n").draft == "@note " && command("rem").draft == "@reminder ")
        #expect(!command("n").engineState.isAsciiMode && !command("rem").engineState.isAsciiMode)
    }

    @Test func noteSavesTheTextAndInsertsNothing() {
        let c = command("n")
        #expect(c.markedText == "note › ")
        type("nihao", c)
        _ = c.handleKeyDown(spaceKey)
        let r = c.handleKeyDown(enterKey)
        #expect(r.handled && commits(r).isEmpty)
        #expect(r.effects == [.hidePanel, .updateMarkedText, .saveNote(text: "你好"), .commandUsed("note")])
        #expect(c.phase == .idle && c.draft.isEmpty && c.markedText.isEmpty && !c.isLevelTwo && c.activeCommand == nil)
        let s = command("n")
        s.secureInputActive = { true }
        type("nihao", s)
        _ = s.handleKeyDown(spaceKey)
        #expect(s.handleKeyDown(enterKey).effects.contains(.saveNote(text: "你好")))
        let p = command("n")
        _ = paste("看 @py 2**10", into: p)
        #expect(p.handleKeyDown(enterKey).effects.contains(.saveNote(text: "看 @py 2**10")))
    }

    @Test func noteWithNothingAfterItOnlyHints() {
        let c = command("n")
        #expect(c.handleKeyDown(enterKey).effects == [.notice("在命令后面写上内容")] && c.draft == "@note ")
        #expect(paste("买牛奶", into: c) == [.updateMarkedText, .showPanel] && c.draft == "@note 买牛奶")
        #expect(c.handleKeyDown(enterKey).effects.contains(.saveNote(text: "买牛奶")))
    }

    @Test func aNoteKeepsItsLines() {
        let c = command("n")
        #expect(paste("牛奶\n鸡蛋\r\n面包\n", into: c) == [.updateMarkedText, .showPanel])
        #expect(c.draft == "@note 牛奶\n鸡蛋\r\n面包" && c.markedText == "note › 牛奶 ↵ 鸡蛋 ↵ 面包" && c.markedCursor == c.markedText.count)
        #expect(c.handleKeyDown(enterKey).effects.contains(.saveNote(text: "牛奶\n鸡蛋\r\n面包")))
        let t = command("n")
        _ = paste("  a\tb  c\u{1B}[0m\u{0}\n\n d  ", into: t)
        #expect(t.draft == "@note a\tb  c[0m\n\n d")
        type("nihao", t)
        _ = t.handleKeyDown(spaceKey)
        #expect(t.markedText == "note › a\tb  c[0m ↵  ↵  d你好")
        let long = command("n")
        #expect(paste(String(repeating: "字", count: Composer.maxNoteLength + 1), into: long) == [.notice(long.messages.noteTooLong)])
        #expect(paste(String(repeating: "字", count: Composer.maxNoteLength), into: long) == [.updateMarkedText, .showPanel])
        #expect(long.sentText.count == Composer.maxNoteLength && Composer.maxNoteLength == 20_000)
        #expect(Composer.Messages.chinese.noteTooLong == "剪贴板里的文字太长：最多 20000 字")
        let question = command("q")
        _ = paste("牛奶\n鸡蛋", into: question)
        #expect(question.draft == "@question 牛奶鸡蛋")
    }

    @Test func theCaretBeforeAPastedLineBreakShowsWhereItIs() {
        let c = command("n")
        _ = paste("a\nb\nc", into: c)
        _ = c.handleKeyDown(arrow(VirtualKey.left))
        _ = c.handleKeyDown(arrow(VirtualKey.left))
        #expect(c.markedCursor == "note › a ↵ b".count)
        for _ in 0..<2 { _ = c.handleKeyDown(arrow(VirtualKey.left)) }
        #expect(c.markedCursor == "note › a".count)
        type("nihao", c)
        #expect(c.markedText.hasPrefix("note › a") && c.markedText.hasSuffix(" ↵ b ↵ c"))
        #expect(c.markedCursor == c.markedText.count - " ↵ b ↵ c".count)
        _ = c.handleKeyDown(spaceKey)
        #expect(c.draft == "@note a你好\nb\nc" && c.markedText == "note › a你好 ↵ b ↵ c" && c.markedCursor == "note › a你好".count)
    }

    @Test func aNoteThatCouldNotBeSavedComesBack() {
        let c = command("n")
        type("nihao", c)
        _ = c.handleKeyDown(spaceKey)
        _ = c.handleKeyDown(enterKey)
        #expect(c.phase == .idle)
        #expect(c.restoreDraft(.note, text: "牛奶\n鸡蛋") == [.updateMarkedText, .showPanel])
        #expect(c.draft == "@note 牛奶\n鸡蛋" && c.markedText == "note › 牛奶 ↵ 鸡蛋" && c.phase == .drafting && !c.isLevelTwo)
        #expect(c.handleKeyDown(enterKey).effects.contains(.saveNote(text: "牛奶\n鸡蛋")))
        let busy = command("n")
        type("wo", busy)
        #expect(busy.restoreDraft(.note, text: "买牛奶") == nil && busy.draft == "@note " && busy.markedText == "note › wo")
        let typing = composer().0
        type("ni", typing)
        #expect(typing.restoreDraft(.note, text: "买牛奶") == nil && typing.markedText == "ni")
        let choosing = confirming(tomorrow3pm)
        #expect(choosing.restoreDraft(.reminder, text: "明天下午3点给张三打电话") == nil && choosing.phase == .choosing)
    }

    func noteWithLines(_ lines: String = "cd ~/project\nrm -rf build\nmake install") -> Composer {
        let c = command("n")
        _ = paste(lines, into: c)
        return c
    }

    @Test func aNoteWithLineBreaksIsNeverInsertedAsTyped() {
        let lines = "cd ~/project\nrm -rf build\nmake install"
        let unsaved: [Composer.Effect] = [.hidePanel, .updateMarkedText, .copy(lines), .notice("笔记还没存，原文已复制到剪贴板")]
        let focus = noteWithLines()
        #expect(focus.draft == "@note " + lines && focus.markedText == "note › cd ~/project ↵ rm -rf build ↵ make install")
        #expect(focus.commitAll() == unsaved && focus.phase == .idle && focus.draft.isEmpty && focus.markedText.isEmpty)
        let secure = noteWithLines()
        #expect(secure.commitAsTyped() == unsaved && secure.phase == .idle && secure.draft.isEmpty)
        let shift = noteWithLines()
        #expect(shift.handleKeyDown(shiftReturn) == .consumed(unsaved) && shift.phase == .idle && shift.draft.isEmpty)
        #expect(Composer.Messages.english.noteNotSaved == "The note wasn't saved; its text is on the clipboard")
        let pinyin = noteWithLines("牛奶\n鸡蛋")
        type("nihao", pinyin)
        let converted = pinyin.commitAll()
        #expect(commits(converted).isEmpty && converted.contains(.copy("牛奶\n鸡蛋你好")))
        let raw = noteWithLines("牛奶\n鸡蛋")
        type("nihao", raw)
        let asTyped = raw.commitAsTyped()
        #expect(commits(asTyped).isEmpty && asTyped.contains(.copy("牛奶\n鸡蛋nihao")))
        let spoken = noteWithLines("牛奶\n鸡蛋")
        _ = startDictation(spoken)
        _ = spoken.voiceText("面包", id: 1)
        let heard = spoken.commitAll()
        #expect(commits(heard).isEmpty && heard.first == .cancelVoice(id: 1) && heard.contains(.copy("牛奶\n鸡蛋面包")))
        let back = composer().0
        _ = back.restoreDraft(.note, text: "牛奶\n鸡蛋")
        #expect(back.commitAll() == [.hidePanel, .updateMarkedText, .copy("牛奶\n鸡蛋"), .notice("笔记还没存，原文已复制到剪贴板")])
        let shortcut = noteWithLines()
        shortcut.pastesIntoDraft = false
        #expect(shortcut.handleKeyDown(k("a", mods: .command)) == .passThrough && shortcut.draft == "@note " + lines)
        let paste = shortcut.handleKeyDown(KeyEvent(keyCode: 0x09, characters: "v", modifiers: .command))
        let readsClipboard = paste.effects.contains { if case .readClipboard = $0 { true } else { false } }
        #expect(paste.handled && readsClipboard && shortcut.draft == "@note " + lines)
        let one = command("n")
        type("nihao", one)
        _ = one.handleKeyDown(spaceKey)
        #expect(commits(one.commitAll()) == ["@note 你好"])
        let oneRaw = command("n")
        type("nihao", oneRaw)
        #expect(commits(oneRaw.commitAsTyped()) == ["@note nihao"])
        let oneShift = command("n")
        type("nihao", oneShift)
        _ = oneShift.handleKeyDown(spaceKey)
        #expect(commits(oneShift.handleKeyDown(shiftReturn)) == ["@note 你好"])
        let oneLatin = noteWithLines("buy milk")
        let r = oneLatin.handleKeyDown(k("a", mods: .command))
        #expect(!r.handled && commits(r) == ["@note buy milk"])
    }

    @Test func noCommandListInsideANoteAReminderOrASearch() {
        for (letters, name) in [("n", "note"), ("rem", "reminder")] {
            let c = command(letters)
            _ = paste("看", into: c)
            #expect(c.handleKeyDown(at).effects == [.updateMarkedText, .showPanel] && c.draft == "@\(name) 看@")
            #expect(c.paletteQuery == nil && c.paletteMatches.isEmpty, "\(name)")
            type("p", c)
            #expect(c.paletteQuery == nil && c.markedText == "\(name) › 看＠p", "\(name): \(c.markedText)")
            _ = c.handleKeyDown(spaceKey)
            let sent = c.handleKeyDown(enterKey).effects
            #expect(name == "note" ? sent.contains(.saveNote(text: "看@p")) : sent.first == .previewReminder(input: "看@p", id: 1),
                    "\(name): \(sent)")
        }
        let open = command("o")
        _ = paste("报告", into: open)
        _ = open.handleKeyDown(at)
        type("r", open)
        #expect(open.draft == "@open 报告@r" && open.paletteQuery == nil && open.markedText == "open › 报告＠r")
        #expect(open.handleKeyDown(enterKey).effects.first == .search(query: "报告@r", id: 1))
        let pasted = command("n")
        _ = paste("看 @js 2**10", into: pasted)
        #expect(pasted.markedText == "note › 看 ＠js 2**10")
        let question = command("q")
        type("nihao", question)
        _ = question.handleKeyDown(spaceKey)
        _ = question.handleKeyDown(at)
        #expect(question.paletteQuery == "" && question.paletteMatches == [.js])
    }

    @Test func noCommandListInsideATerminalCommand() {
        let sh = CustomCommand(name: "sh", type: .terminal, argv: ["zsh", "-c", "{input}"])
        let catalog = Command.catalog([sh])
        func start(_ letters: String) -> Composer {
            let (c, _) = composer(key: .enter)
            c.commands = catalog
            _ = c.handleKeyDown(at)
            type(letters, c)
            _ = c.handleKeyDown(tab)
            return c
        }
        let claude = start("ag")
        type("nihao", claude)
        _ = claude.handleKeyDown(spaceKey)
        #expect(claude.handleKeyDown(at).effects == [.updateMarkedText, .showPanel] && claude.draft == "@agent 你好@")
        #expect(claude.paletteQuery == nil && claude.paletteMatches.isEmpty && claude.markedText == "agent › 你好＠")
        type("r", claude)
        #expect(claude.paletteQuery == nil && claude.markedText == "agent › 你好＠r", "\(claude.markedText)")
        _ = claude.handleKeyDown(spaceKey)
        #expect(claude.handleKeyDown(enterKey).effects.contains(.runInTerminal(prompt: "你好@r")))
        let shell = start("sh")
        type("ls", shell)
        _ = shell.handleKeyDown(spaceKey)
        _ = shell.handleKeyDown(at)
        #expect(shell.paletteQuery == nil && shell.paletteMatches.isEmpty)
        type("py", shell)
        #expect(shell.draft == "@sh ls @py" && shell.paletteQuery == nil && shell.markedText == "sh › ls ＠py", "\(shell.markedText)")
        #expect(shell.handleKeyDown(enterKey).effects.contains(.launchInTerminal(argv: ["zsh", "-c", "ls @py"])))
        let pasted = start("ag")
        _ = paste("你好@py 2**10", into: pasted)
        #expect(pasted.markedText == "agent › 你好＠py 2**10")
    }

    @Test func reminderIsShownToConfirmThenAdded() {
        let c = command("rem")
        type("nihao", c)
        _ = c.handleKeyDown(spaceKey)
        let preview = c.handleKeyDown(enterKey)
        #expect(preview.effects == [.previewReminder(input: "你好", id: 1), .updateMarkedText, .showPanel,
                                    .commandUsed("reminder")])
        #expect(c.phase == .translating(id: 1) && c.activeCommand == .reminder && c.choices.isEmpty)
        let reminder = tomorrow3pm
        #expect(c.receiveReminder(reminder, id: 2).isEmpty)
        #expect(c.receiveReminder(reminder, id: 1) == [.showPanel])
        #expect(c.phase == .choosing && c.choices == [Composer.Choice(label: "1", kind: .reminder(reminder), text: "给张三打电话",
                                                                     isComplete: true)])
        #expect(c.highlighted == 0 && c.markedText == "reminder › 你好" && c.pendingReminder == reminder)
        #expect(c.handleKeyDown(commandC) == .consumed([.copy("给张三打电话"), .notice("已复制")]) && c.phase == .choosing)
        #expect(c.handleKeyDown(escKey).effects == [.updateMarkedText, .showPanel])
        #expect(c.phase == .drafting && c.draft == "@reminder 你好" && c.choices.isEmpty && c.pendingReminder == nil)
        #expect(c.handleKeyDown(enterKey).effects.first == .previewReminder(input: "你好", id: 2))
        _ = c.receiveReminder(reminder, id: 2)
        let add = c.handleKeyDown(enterKey)
        #expect(add.effects == [.hidePanel, .updateMarkedText, .addReminder(reminder, input: "你好")] && commits(add).isEmpty)
        #expect(c.phase == .idle && c.draft.isEmpty && c.markedText.isEmpty && c.pendingReminder == nil)
        for key in [spaceKey, k("1")] {
            let d = confirming(reminder)
            #expect(d.handleKeyDown(key).effects.last == .addReminder(reminder, input: "你好") && d.phase == .idle)
        }
        #expect(c.restoreDraft(.reminder, text: "你好") == [.updateMarkedText, .showPanel] && c.draft == "@reminder 你好")
        #expect(c.handleKeyDown(enterKey).effects.first == .previewReminder(input: "你好", id: 3))
    }

    @Test func otherDigitsOnTheConfirmRowGoOnWithTheText() {
        for digit in ["3", "0", "9"] {
            let c = confirming(tomorrow3pm)
            let r = c.handleKeyDown(k(digit))
            #expect(r.handled && commits(r).isEmpty && !r.effects.contains { if case .addReminder = $0 { return true } else { return false } })
            #expect(c.phase == .drafting && c.draft == "@reminder 你好" + digit && c.pendingReminder == nil, "\(digit)")
        }
    }

    @Test func reminderStaysOnThisMac() {
        let c = command("rem")
        c.secureInputActive = { true }
        #expect(c.handleKeyDown(enterKey).effects == [.notice("在命令后面写上内容")])
        _ = paste("明天看 @py 2**10", into: c)
        #expect(c.handleKeyDown(enterKey).effects.first == .previewReminder(input: "明天看 @py 2**10", id: 1))
    }

    @Test func reminderWithOnlyATimeAsksWhatFor() {
        let onlyTime = ReminderDraft(title: "", due: DateComponents(year: 2026, month: 10, day: 10, hour: 15, minute: 0), hasTime: true)
        let c = confirming(onlyTime)
        #expect(c.phase == .failed("写上要提醒的事，比如「明天下午3点给张三打电话」") && c.choices.isEmpty)
        #expect(Composer.Messages.english.reminderWithoutTitle.hasPrefix("Write what to be reminded of"))
        for key in [ActionKey.enter, .space, .optionSpace, .optionTap] {
            for press in [enterKey, spaceKey, escKey] {
                let d = confirming(onlyTime, key: key)
                guard case .failed = d.phase else {
                    Issue.record("\(key): not failed (\(d.phase))")
                    continue
                }
                let r = d.handleKeyDown(press)
                #expect(r.handled && commits(r).isEmpty && d.phase == .drafting && d.draft == "@reminder 你好", "\(key) \(press.keyCode)")
            }
        }
        let o = confirming(onlyTime, key: .optionSpace)
        #expect(commits(o.handleKeyDown(optionSpace)).isEmpty && o.phase == .drafting)
        let t = confirming(onlyTime, key: .optionTap)
        #expect(commits(tapOption(t, at: 5)).isEmpty && t.phase == .drafting)
        let digit = confirming(onlyTime)
        _ = digit.handleKeyDown(k("3"))
        #expect(digit.draft == "@reminder 你好3" && digit.phase == .drafting)
    }
}

struct NotesFormatTests {
    @Test func aNotesBodyIsEscapedHTMLALinePerLine() {
        #expect(NotesFormat.html("a<b> & \"c\"\n\nd") == "<div>a&lt;b&gt; &amp; &quot;c&quot;</div><div><br></div><div>d</div>")
        #expect(NotesFormat.html("牛奶\r\n鸡蛋\u{2028}面包") == "<div>牛奶</div><div>鸡蛋</div><div>面包</div>")
        #expect(NotesFormat.html("a  b c") == "<div>a&nbsp;&nbsp;b c</div>")
        #expect(NotesFormat.html(" a ") == "<div>&nbsp;a&nbsp;</div>" && NotesFormat.html(" ") == "<div>&nbsp;</div>")
        #expect(NotesFormat.html("") == "<div><br></div>")
    }

    @Test func aNotesTitleIsItsFirstLine() {
        #expect(NotesFormat.title(of: "\n  周会要点  \n第二行") == "周会要点")
        #expect(NotesFormat.title(of: String(repeating: "长", count: 100)) == String(repeating: "长", count: 80))
        #expect(NotesFormat.title(of: " \n ").isEmpty)
    }

}

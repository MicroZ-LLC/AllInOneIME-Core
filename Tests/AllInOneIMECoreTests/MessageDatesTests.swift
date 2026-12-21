import AllInOneIMETestSupport
import CoreGraphics
import Foundation
import Testing
@testable import AllInOneIMECore

@Suite(FrontContextSwitchedOn())
struct MessageDatesTests {
    let at = KeyEvent(keyCode: 0x13, characters: "@", charactersIgnoringModifiers: "@", modifiers: .shift)
    let tab = KeyEvent(keyCode: VirtualKey.tab, characters: "\t")
    let controlV = KeyEvent(keyCode: 0x09, characters: "\u{16}", charactersIgnoringModifiers: "v", modifiers: .control)

    func conversation(_ messages: [String]) -> FrontContext {
        FrontContext(app: "Slack", source: .conversation(name: "general", messages: messages))
    }

    func outsideTheData(_ prompt: String) -> String {
        let tags = try! NSRegularExpression(pattern: #"<(front_window|window|screenshot)(?: [^>\n]*)?>\n[\s\S]*?</\1>"#)
        let range = NSRange(prompt.startIndex..., in: prompt)
        let bare = tags.stringByReplacingMatches(in: prompt, range: range, withTemplate: "")
        return bare.components(separatedBy: "\n").filter { !$0.hasPrefix(">") }.joined(separator: "\n")
    }

    func saysDatesAreUnknown(_ prompt: String) -> Bool {
        let rest = outsideTheData(prompt).lowercased()
        return rest.contains("dates") && rest.contains("unknown") && rest.contains("guess")
    }

    func line(_ text: String, x: Double, y: Double, width: Double = 0.3) -> RecognizedLine {
        RecognizedLine(text: text, box: CGRect(x: x, y: y, width: width, height: 0.03), confidence: 0.9)
    }

    func them(_ text: String, y: Double) -> RecognizedLine { line(text, x: 0.05, y: y) }
    func me(_ text: String, y: Double) -> RecognizedLine { line(text, x: 0.6, y: y, width: 0.35) }
    func centred(_ text: String, y: Double) -> RecognizedLine { line(text, x: 0.4, y: y, width: 0.2) }

    func composer(readsWindow: Bool = true) -> Composer {
        let c = Composer(engine: FakeEngine(), actionKey: .enter)
        c.setInputMode(.english)
        c.commands = Command.catalog([])
        c.inputLanguages = [.chinese, .english]
        c.readsFrontContext = { readsWindow }
        return c
    }

    func startReply(_ c: Composer) -> [Composer.Effect] {
        _ = c.handleKeyDown(at)
        for ch in "reply" { _ = c.handleKeyDown(k(String(ch))) }
        return c.handleKeyDown(tab).effects
    }

    func input(_ effects: [Composer.Effect]) -> String? {
        for effect in effects {
            if case let .startCommand(_, input, _) = effect { return input }
        }
        return nil
    }

    func replyWithWindow(_ messages: [String]) throws -> String {
        let c = composer()
        let asks = startReply(c) + c.handleKeyDown(enterKey).effects
        let id = try #require(asks.compactMap { if case let .readFrontContext(id) = $0 { id } else { nil } }.first)
        _ = c.frontContextRead(conversation(messages), id: id)
        return try #require(input(c.handleKeyDown(enterKey).effects))
    }

    func replyWithScreenshot(_ lines: [RecognizedLine]) throws -> String {
        let c = composer(readsWindow: false)
        _ = startReply(c)
        guard case let .readClipboard(read)? = c.handleKeyDown(controlV).effects.last,
              case let .recognizeText(_, id)? = c.pasted(.image(Data([1, 2, 3])), id: read).last else {
            Issue.record("no recognition")
            return ""
        }
        _ = c.recognized(ScreenText(lines: lines), id: id)
        return try #require(input(c.handleKeyDown(enterKey).effects))
    }

    @Test func aTimeLineStaysWithTheMessageThatFollowsIt() {
        let transcript = ChatTranscript.make(lines: [
            centred("昨天 14:32", y: 0.10), them("明天下午三点开会", y: 0.20), me("好的", y: 0.30),
        ])
        #expect(transcript.text == "them: [昨天 14:32] 明天下午三点开会\nme: 好的")
        #expect(transcript.messages.count == 2)
        #expect(transcript.last(3) == ["明天下午三点开会"])
    }

    @Test func anUnlabelledTranscriptAndPlainTextCarryTheTimeToo() {
        let transcript = ChatTranscript.make(lines: [centred("昨天 14:32", y: 0.10), them("text", y: 0.20)])
        #expect(!transcript.labelled)
        #expect(transcript.text == "[昨天 14:32] text")
        #expect(transcript.plainText == "[昨天 14:32] text")
        #expect(transcript.last(3) == ["text"])
    }

    @Test func twoTimeLinesInARowShareOneBracket() {
        let transcript = ChatTranscript.make(lines: [
            centred("昨天", y: 0.10), centred("14:32", y: 0.15), them("text", y: 0.25),
        ])
        #expect(transcript.text == "[昨天 14:32] text")
        #expect(transcript.messages.count == 1)
    }

    @Test func aTimeAfterTheLastMessageGoesWithItOnlyIfItHasNone() {
        let bare = ChatTranscript.make(lines: [them("hi", y: 0.10), me("ok", y: 0.20), centred("14:32", y: 0.30)])
        #expect(bare.text == "them: hi\nme: [14:32] ok")
        #expect(bare.messages.count == 2)
        let dated = ChatTranscript.make(lines: [
            centred("昨天 09:10", y: 0.10), them("hi", y: 0.20), me("ok", y: 0.30), centred("14:32", y: 0.40),
        ])
        #expect(dated.text == "them: [昨天 09:10] hi\nme: [14:32] ok")
        #expect(dated.messages.count == 2)
        let dropped = ChatTranscript.make(lines: [
            them("hi", y: 0.10), centred("昨天 09:10", y: 0.20), me("ok", y: 0.30), centred("14:32", y: 0.40),
        ])
        #expect(dropped.text == "them: hi\nme: [昨天 09:10] ok")
        #expect(dropped.messages.count == 2)
    }

    @Test func messagesWithoutAnyDateInAFrontWindowPromptSaySoOutsideTheData() {
        let prompt = Prompt.withFrontContext("what now?", conversation(["Alice: lunch at 12:30?", "Bob: ok", "42"]), limit: 4000)
        #expect(saysDatesAreUnknown(prompt), "\(prompt)")
        #expect(prompt.contains("Alice: lunch at 12:30?"))
    }

    @Test(arguments: [
        ["昨天 14:32", "Alice: lunch?"],
        ["October 3, 2026", "Alice: lunch?"],
        ["Yesterday 9:10 PM", "Alice: lunch?"],
        ["Alice 10:32: hi", "Bob: ok"],
        ["Alice: lunch?", "Bob, Oct 3 at 10:32 AM: ok"],
        ["[2026-10-03 09:15] Bob: ok"],
        ["Bob: ok [10:32]"],
    ])
    func aTimeReadWithAMessageMeansNoSentenceAndTheTimeIsInThePrompt(messages: [String]) {
        let prompt = Prompt.withFrontContext("what now?", conversation(messages), limit: 4000)
        #expect(!saysDatesAreUnknown(prompt), "\(prompt)")
        #expect(prompt.contains(messages[0]), "\(prompt)")
    }

    @Test func aTimeInAMessagesOwnWordsIsNotADateReadWithIt() {
        let plain = Prompt.withFrontContext("what now?", conversation(["Alice", "see you at 14:30 by the door", "Bob", "ok"]), limit: 4000)
        #expect(saysDatesAreUnknown(plain), "\(plain)")
        let paragraph = "We could all meet in the lobby of the old office building on the corner of the street at 14:30 and then walk over together"
        #expect(paragraph.count > 80)
        let long = Prompt.withFrontContext("what now?", conversation([paragraph + ": yes"]), limit: 4000)
        #expect(saysDatesAreUnknown(long), "\(long)")
    }

    @Test func aDateCutAwayByTheLimitLeavesTheSentence() {
        let messages = ["Bob 10:32: old", "Alice: lunch at noon?", "Bob: ok"]
        let clipped = Prompt.withFrontContext("what now?", conversation(messages), limit: 30)
        #expect(!clipped.contains("old") && saysDatesAreUnknown(clipped), "\(clipped)")
        let whole = Prompt.withFrontContext("what now?", conversation(messages), limit: 4000)
        #expect(!saysDatesAreUnknown(whole), "\(whole)")
    }

    @Test func otherSourcesGetNoSentence() {
        let sources: [FrontContext.Source] = [
            .files([FrontContext.File(name: "notes.txt", contents: "Alice: lunch at 12:30?")]),
            .window(title: "Chat", lines: ["Alice: lunch at 12:30?", "Bob: ok"]),
            .page(PageContext(url: "https://example.com", title: "Chat", visible: "Alice: lunch?")),
        ]
        for source in sources {
            let prompt = Prompt.withFrontContext("what now?", FrontContext(app: "Slack", source: source), limit: 4000)
            #expect(!saysDatesAreUnknown(prompt), "\(prompt)")
        }
    }

    @Test func aReplyFromAWindowOrAScreenshotSaysWhenNoDateWasRead() throws {
        let window = try replyWithWindow(["Alice: lunch at 12:30?", "Bob: ok"])
        #expect(window.contains("<window>") && saysDatesAreUnknown(window), "\(window)")
        let dated = try replyWithWindow(["[2026-10-03 09:15] Alice: lunch?", "Bob: ok"])
        #expect(dated.contains("[2026-10-03 09:15]") && !saysDatesAreUnknown(dated), "\(dated)")
        let shot = try replyWithScreenshot([them("lunch tomorrow?", y: 0.1), me("ok", y: 0.2)])
        #expect(shot.contains("<screenshot>") && saysDatesAreUnknown(shot), "\(shot)")
        let datedShot = try replyWithScreenshot([centred("昨天 14:32", y: 0.1), them("lunch tomorrow?", y: 0.2), me("ok", y: 0.3)])
        #expect(datedShot.contains("them: [昨天 14:32] lunch tomorrow?") && !saysDatesAreUnknown(datedShot), "\(datedShot)")
    }

    @Test func aHandoffOfAConversationSaysWhenNoDateWasRead() {
        let rounds = [QuestionChat.Round(question: "what did Alice want?", answer: "")]
        let undated = ChatHandoff.prompt(rounds, front: conversation(["Alice: lunch at 12:30?", "Bob: ok"]))
        #expect(saysDatesAreUnknown(undated), "\(undated)")
        let dated = ChatHandoff.prompt(rounds, front: conversation(["Oct 3, 2026", "Alice: lunch?", "Bob: ok"]))
        #expect(dated.contains("Oct 3, 2026") && !saysDatesAreUnknown(dated), "\(dated)")
        let files = ChatHandoff.prompt(rounds, front: FrontContext(app: "Finder", source: .files([FrontContext.File(name: "a.txt")])))
        #expect(!saysDatesAreUnknown(files), "\(files)")
    }
}

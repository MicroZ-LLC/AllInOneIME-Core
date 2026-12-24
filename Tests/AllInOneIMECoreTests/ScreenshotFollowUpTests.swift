import AllInOneIMETestSupport
import CoreGraphics
import Foundation
import Testing
@testable import AllInOneIMECore

@Suite(FrontContextSwitchedOn())
struct ScreenshotFollowUpTests {
    let at = KeyEvent(keyCode: 0x13, characters: "@", charactersIgnoringModifiers: "@", modifiers: .shift)
    let tab = KeyEvent(keyCode: VirtualKey.tab, characters: "\t")
    let controlV = KeyEvent(keyCode: 0x09, characters: "\u{16}", charactersIgnoringModifiers: "v", modifiers: .control)

    static func sentence(_ tag: String) -> String {
        "The latest message in <\(tag)> is the user's own: write 3 follow-ups to it, what the user would send next after it, "
            + "not replies to the messages before it. The user wrote it and nobody has answered yet: go on from it as its writer, "
            + "never thank for it, confirm it or answer it."
    }

    func line(_ text: String, x: Double, y: Double, width: Double) -> RecognizedLine {
        RecognizedLine(text: text, box: CGRect(x: x, y: y, width: width, height: 0.03), confidence: 0.9)
    }

    func them(_ text: String, y: Double) -> RecognizedLine { line(text, x: 0.05, y: y, width: 0.3) }
    func me(_ text: String, y: Double) -> RecognizedLine { line(text, x: 0.6, y: y, width: 0.35) }
    func centred(_ text: String, y: Double) -> RecognizedLine { line(text, x: 0.4, y: y, width: 0.2) }

    func composer(readsWindow: Bool) -> Composer {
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

    func noticed(_ effects: [Composer.Effect], by c: Composer) -> Bool {
        let followUp = FrontContext.followUp(InterfaceWords(language: c.messages.language))
        return effects.contains { effect in
            if case let .notice(text) = effect { return text == followUp }
            return false
        }
    }

    func pasteScreenshot(_ c: Composer) throws -> Int {
        _ = startReply(c)
        let reading = c.handleKeyDown(controlV).effects
        let read = try #require(reading.compactMap { if case let .readClipboard(id) = $0 { id } else { nil } }.first)
        let recognizing = c.pasted(.image(Data([1, 2, 3])), id: read)
        return try #require(recognizing.compactMap { if case let .recognizeText(_, id) = $0 { id } else { nil } }.first)
    }

    func replyWithScreenshot(_ lines: [RecognizedLine]) throws -> (input: String, noticed: Bool) {
        let c = composer(readsWindow: false)
        let id = try pasteScreenshot(c)
        _ = c.recognized(ScreenText(lines: lines), id: id)
        let effects = c.handleKeyDown(enterKey).effects
        return (try #require(input(effects)), noticed(effects, by: c))
    }

    func replyEnteredWhileReading(_ lines: [RecognizedLine]) throws -> (input: String, noticed: Bool) {
        let c = composer(readsWindow: false)
        let id = try pasteScreenshot(c)
        let waiting = c.handleKeyDown(enterKey).effects
        try #require(input(waiting) == nil)
        let effects = c.recognized(ScreenText(lines: lines), id: id)
        return (try #require(input(effects)), noticed(effects, by: c))
    }

    func replyWithWindow(_ messages: [String]) throws -> (input: String, noticed: Bool) {
        let c = composer(readsWindow: true)
        let asks = startReply(c) + c.handleKeyDown(enterKey).effects
        let id = try #require(asks.compactMap { if case let .readFrontContext(id) = $0 { id } else { nil } }.first)
        _ = c.frontContextRead(FrontContext(app: "Slack", source: .conversation(name: "general", messages: messages)), id: id)
        let effects = c.handleKeyDown(enterKey).effects
        return (try #require(input(effects)), noticed(effects, by: c))
    }

    func expectNoFollowUp(_ reply: (input: String, noticed: Bool)) {
        #expect(!reply.noticed)
        #expect(!reply.input.contains("is the user's own"), "\(reply.input)")
    }

    var endingWithMine: [RecognizedLine] {
        [them("lunch tomorrow?", y: 0.1), me("yes, at noon", y: 0.2)]
    }

    @Test func aScreenshotEndingWithMyMessageGivesAFollowUp() throws {
        let reply = try replyWithScreenshot(endingWithMine)
        #expect(reply.input.contains("me: yes, at noon"), "\(reply.input)")
        #expect(reply.input.contains(Self.sentence("screenshot")), "\(reply.input)")
        #expect(!reply.input.contains("The latest message in <window>"), "\(reply.input)")
        #expect(reply.noticed)
    }

    @Test func enterWhileTheScreenshotIsReadGivesTheFollowUpWhenRead() throws {
        let reply = try replyEnteredWhileReading(endingWithMine)
        #expect(reply.input.contains(Self.sentence("screenshot")), "\(reply.input)")
        #expect(reply.noticed)
    }

    @Test func aScreenshotEndingWithTheirMessageIsNoFollowUp() throws {
        let lines = [them("lunch tomorrow?", y: 0.1), me("yes", y: 0.2), them("at noon then", y: 0.3)]
        expectNoFollowUp(try replyWithScreenshot(lines))
        expectNoFollowUp(try replyEnteredWhileReading(lines))
    }

    @Test func aScreenshotEndingWithACentredLineIsNoFollowUp() throws {
        let lines = [them("lunch tomorrow?", y: 0.1), me("yes", y: 0.2), centred("Bo joined", y: 0.3)]
        expectNoFollowUp(try replyWithScreenshot(lines))
    }

    @Test func aScreenshotWithOnlyMyBubblesIsNoFollowUp() throws {
        expectNoFollowUp(try replyWithScreenshot([me("lunch tomorrow?", y: 0.1), me("at noon", y: 0.2)]))
    }

    @Test func aScreenshotWithOnlyTheirBubblesIsNoFollowUp() throws {
        expectNoFollowUp(try replyWithScreenshot([them("lunch tomorrow?", y: 0.1), them("at noon", y: 0.2)]))
    }

    @Test func aWindowEndingWithMyMessageStillNamesTheWindow() throws {
        let reply = try replyWithWindow(["them: lunch tomorrow?", "me: yes, at noon"])
        #expect(reply.input.contains(Self.sentence("window")), "\(reply.input)")
        #expect(!reply.input.contains("The latest message in <screenshot>"), "\(reply.input)")
        #expect(reply.noticed)
    }

    @Test func aWindowEndingWithTheirMessageIsStillNoFollowUp() throws {
        expectNoFollowUp(try replyWithWindow(["me: lunch tomorrow?", "them: yes, at noon"]))
    }

    @Test(arguments: ["window", "screenshot"])
    func onlyAFollowUpHasTheSentenceAndItStandsBeforeTheConversation(_ tag: String) throws {
        let conversation = "them: lunch tomorrow?\nme: yes, at noon", sentence = Self.sentence(tag)
        var context = tag == "window" ? ReplyContext(window: conversation) : ReplyContext(screenshot: conversation)
        let reply = Prompt.replyMessage(context)
        for words in ["is the user's own", "follow-ups", "nobody has answered yet", "as its writer"] {
            #expect(!reply.contains(words), "\(reply)")
        }
        context.followUp = true
        let followUp = Prompt.replyMessage(context)
        #expect(followUp.replacingOccurrences(of: sentence + "\n", with: "") == reply, "\(followUp)")
        let entered = try tag == "window" ? replyWithWindow(conversation.components(separatedBy: "\n")) : replyWithScreenshot(endingWithMine)
        for request in [followUp, entered.input] {
            let around = request.components(separatedBy: sentence)
            try #require(around.count == 2, "said once: \(request)")
            #expect(!around[0].contains("<\(tag)>\n") && around[1].contains("<\(tag)>\n\(conversation)\n</\(tag)>"), "\(request)")
        }
    }
}

import Foundation
import Testing
@testable import AllInOneIMECore
import AllInOneIMETestSupport

// The independent review of the egress sentinel's fixes (0.7.9/egress-sentinel at abd34f1), each finding reproduced
// end to end through a real `InputSession` (the sentinel's rig, Quality079EgressSentinelRig.swift, used as it is) and,
// where the finding names one, at the function it points at. Written by a separate test author (AGENTS.md rule 11).
//
// 1. Autocomplete checks the text before the caret and after it as one text (`Egress.check`). The review says the line
//    break between them is lost ("Zorquil" + "Vexmar" read as "ZorquilVexmar"): it isn't, `Autocomplete.following`
//    keeps what is between the caret and the next line (it cuts at the line's end, from the start of `after`), so a
//    hidden phrase across the caret, or a hidden word on either side of it, is found without a space typed (these
//    cases pass at abd34f1: the proof). What is real is the review's other half, "retain per-segment matches": read as
//    one text, a card or phone number that ends the line before the caret runs into the digits that start the next
//    line (a number may be written over a line break), the longer number is no valid one, and the card goes in clear,
//    the phone in part (its last group taken with the next line's as another number), where each text hidden on its
//    own (before abd34f1) hid them whole.
// 2. A hand-off quotes what the question was about (`ChatHandoff.quoted`: "> " before each line) before it is hidden:
//    a hidden phrase over two lines of the selection or of the window reads "Zorquil\n> Vexmar", which isn't found,
//    and goes to the coding CLI, the web address or the clipboard as it was. The request itself had it hidden.
// 3. `@agent` waiting for the page (`InputSession.withPage`) starts once the page is in, whatever the field it was
//    written in was told meanwhile: told a password field then, it must not start; moved away from (an ordinary focus
//    change), it still starts, as before (that control passes at abd34f1).
// 4. The page an agent takes along (Terminal or in the background) leaves with its hidden values as placeholders.
//    (A gap of the sentinel's: its rig has no page and no agent in the background. These pass at abd34f1.)
//
// The scans are the sentinel's (`ESScan`), and for the hand-off one more reading: the quote markers taken out, as
// whoever reads the conversation where it goes reads it.

@Suite(.serialized)
struct Quality079EgressReviewAcceptanceTests {
    static let ownStores = Quality079EgressSentinelHiddenAcceptanceTests.ownStores

    static func control() -> String { "plainword" + ESSentinel.letters(5) }

    // MARK: - 1. Autocomplete: the text before the caret and after it, checked as one

    /// What is planted around a caret right after the last character of a line (just typed), the next line starting
    /// at once, and hidden.
    enum AroundCaret: String, CaseIterable, CustomTestStringConvertible, Sendable {
        /// The phrase "Zorquil… Vexmar…" hidden: "Zorquil…" before the caret, "Vexmar…" on the next line.
        case phrase
        /// The word "Zorquil…" hidden, right before the caret.
        case wordBefore
        /// The word "Vexmar…" hidden, first on the next line.
        case wordAfter
        /// A card number (a Visa test number) ending the line, the next line starting with a digit ("2 tickets").
        case cardBefore
        var testDescription: String { rawValue }
    }

    /// End to end: the caret right after the line's last character, no space typed. The request must hold nothing
    /// hidden of either side. The words and the phrase pass at abd34f1 (the review's "ZorquilVexmar" doesn't happen);
    /// the card fails: read with the next line's "2" it is 17 digits, no card, and goes in clear.
    @Test(arguments: AroundCaret.allCases)
    func autocompleteRightAtTheEndOfALineHidesWhatEitherSideHolds(_ planted: AroundCaret) async {
        await withInterfaceLanguage("en") {
            let (first, second) = ("Zorquil" + ESSentinel.letters(4), "Vexmar" + ESSentinel.letters(4))
            let (words, value): ([String], String) = switch planted {
            case .phrase: ([first + " " + second], first + " " + second)
            case .wordBefore: ([first], first)
            case .wordAfter: ([second], second)
            case .cardBefore: ([], "4111 1111 1111 1111")
            }
            let (line, next) = planted == .cardBefore ? ("Card " + value, "2 tickets") : (first, second + " end")
            let control = Self.control()
            let rig = ESRig(words: words, autocomplete: true, app: ESRig.chatApp)
            let head = "Note \(control) \(line.dropLast())"
            rig.host.document = head + "\n" + next
            rig.host.caretOffset = (head as NSString).length
            rig.wait(0.2)
            rig.host.type(String(line.last!))  // nothing between the caret and the line break
            #expect(rig.host.document == "Note \(control) \(line)\n\(next)", "\(rig.host.document)")
            rig.pauseEnds()
            let sinks = rig.sinks()
            #expect(sinks.any("HTTP \(rig.providerHost) body", holds: control),
                    "\(planted): autocomplete asked nothing (the control word reached no request): \(sinks.entries.map(\.sink))")
            let leaks = sinks.leaks(of: value, ignoring: Self.ownStores)
            #expect(leaks.isEmpty, "\(planted): the hidden value left with autocomplete's request: \(leaks)")
        }
    }

    /// A field's text around the caret as autocomplete takes it (`Autocomplete.context`), and what its request must not
    /// hold, spaces taken out (`Converter.autocomplete`, the on-device model's prompt: what any provider is sent).
    struct CaretText: Sendable, CustomTestStringConvertible {
        let name: String
        let words: [String]
        let field: FieldText
        let gone: [String]
        var testDescription: String { name }
    }

    static let caretTexts: [CaretText] = [
        // Pass at abd34f1 (the proof that the line break is kept: `Autocomplete.context` gives `after` "\nVexmar end").
        CaretText(name: "phrase over the line break", words: ["Zorquil Vexmar"],
                  field: FieldText(before: "Note Zorquil", after: "\nVexmar end"), gone: ["Zorquil", "Vexmar"]),
        CaretText(name: "word before the caret", words: ["Zorquil"],
                  field: FieldText(before: "Note Zorquil", after: "\nVexmar end"), gone: ["Zorquil"]),
        CaretText(name: "word first on the next line", words: ["Vexmar"],
                  field: FieldText(before: "Note Zorquil", after: "\nVexmar end"), gone: ["Vexmar"]),
        // Fail at abd34f1. A Visa test number (Luhn-valid) ending the line, the next line starting with a digit.
        CaretText(name: "card number before the caret", words: [],
                  field: FieldText(before: "Card 4111 1111 1111 1111", after: "\n2 tickets"), gone: ["4111111111111111"]),
        // A phone number ending the line, the next line two groups of digits: "0958\n1234 5678" is hidden as a phone,
        // "+44 20 7946" goes in clear.
        CaretText(name: "phone number before the caret", words: [],
                  field: FieldText(before: "Call +44 20 7946 0958", after: "\n1234 5678 people"), gone: ["+44207946"]),
    ]

    @Test(arguments: caretTexts)
    func autocompleteRequestHoldsNothingHiddenOfTheTextAroundTheCaret(_ test: CaretText) async throws {
        let model = ContinuingModel { _ in " soon." }
        var config = Config.default
        config.provider = .apple
        config.redaction = RedactionSettings(enabled: true, customWords: test.words)
        let fixed = config
        let converter = Converter(loadConfig: { fixed }, appleModel: model)
        let context = try #require(Autocomplete.context(test.field), "\(test.name): autocomplete asks nothing here")
        _ = try await converter.autocomplete(context, app: nil)
        let prompt = try #require(model.requests.first?.prompt)
        let squeezed = prompt.filter { !$0.isWhitespace }
        for value in test.gone {
            #expect(!squeezed.localizedCaseInsensitiveContains(value), "\(test.name): \(value) was sent: \(prompt.suffix(160))")
        }
    }

    /// Texts checked together (`Egress.check`) as autocomplete gives them (the line break with the text after the
    /// caret), and a value the first hides on its own.
    struct TogetherCase: Sendable, CustomTestStringConvertible {
        let name: String
        let texts: [String]
        let value: String
        var testDescription: String { name }
    }

    static let togetherCases: [TogetherCase] = [
        TogetherCase(name: "card, then a line starting with a digit", texts: ["Card 4111 1111 1111 1111", "\n2 tickets"],
                     value: "4111 1111 1111 1111"),
        TogetherCase(name: "phone, then a line of two groups of digits", texts: ["Call +44 20 7946 0958", "\n1234 5678 people"],
                     value: "+44 20 7946"),
    ]

    /// The review's "retain per-segment matches", at `Egress.check` (Egress.swift: `texts.joined()`): read as one text,
    /// a value running from one text into the next is found; what a text hides on its own must still be hidden.
    @Test(arguments: togetherCases)
    func checkingTextsTogetherHidesWhatEachHidesOnItsOwn(_ test: TogetherCase) {
        let settings = RedactionSettings(enabled: true)
        let alone = Egress.check([test.texts[0]], to: .provider, settings: settings)
        #expect(alone.hiddenCount == 1 && alone.sent([])?.first?.contains(test.value) == false,
                "\(test.name): on its own the value isn't hidden (the case is wrong): \(alone)")
        let together = Egress.check(test.texts, to: .provider, settings: settings)
        let sent = together.sent(test.texts) ?? []
        #expect(sent.count == test.texts.count, "\(test.name): \(sent)")
        #expect(!sent.joined().contains(test.value), "\(test.name): checked together, it went: \(sent)")
    }

    // MARK: - 2. A hand-off quotes what the question was about

    /// What an `@question` was about: the field's selection, or the window in front (Ask AI's second row).
    enum Attached: String, CaseIterable, CustomTestStringConvertible, Sendable {
        case selection, window
        var testDescription: String { rawValue }
    }

    /// Whether `value` can be read in `text` (the sentinel's readings), or in it with Markdown's quote markers taken
    /// out of every line ("> ", after the address's escapes are undone): a quoted block read as the text it quotes.
    static func holds(_ text: String, _ value: String) -> Bool {
        let decoded = text.replacingOccurrences(of: "+", with: " ").removingPercentEncoding ?? text
        let unquoted = decoded.replacingOccurrences(of: #"(?m)^[ \t]*>[ \t]?"#, with: "", options: .regularExpression)
        return ESScan.holds(text, value) || ESScan.holds(unquoted, value)
    }

    static func leaks(_ sinks: ESSinks, of value: String) -> [String] {
        sinks.entries.filter { entry in !ownStores.contains { entry.sink.hasPrefix($0) } && holds(entry.text, value) }
            .map { "\($0.sink): \($0.text.prefix(200))" }
    }

    /// A hidden phrase written over two lines ("Zorquil…\nVexmar…") in what the question was about: hidden in the
    /// question's request, and so in the conversation handed on to Claude Code (the CLI's prompt), to Claude on the web
    /// (the address) and to Gemini (the clipboard to paste there).
    @Test(arguments: Attached.allCases, [ChatHandoff.Destination.claudeCode, .claudeWeb, .gemini])
    func aPhraseOverTwoLinesOfWhatTheQuestionWasAboutStaysHiddenWhenHandedOn(_ attached: Attached,
                                                                             _ destination: ChatHandoff.Destination) async {
        await withInterfaceLanguage("en") {
            let sentinel = ESSentinel.make(.hiddenWord, .splitLines)
            let halves = sentinel.planted.components(separatedBy: "\n")
            let control = Self.control()
            let rig = ESRig(words: sentinel.words, app: attached == .window ? ESRig.editor : ESRig.chatApp)
            rig.edit { $0.questionContinueIn = [destination] }
            switch attached {
            case .selection:
                rig.host.document = "\(control) and \(sentinel.planted) today"
                rig.host.selection = 0..<(rig.host.document as NSString).length
                rig.host.type("@question")
                rig.host.press(FakeHost.tab)
                rig.host.type("explain")
            case .window:
                rig.window.withLock { $0 = FrontContext(app: "Notes", source: .window(title: "Plans", lines: [
                    "Eggs \(control)", "Code \(halves[0])", "\(halves[1]) today",
                ])) }
                rig.pick("question")
                rig.host.type("summarize this")
                rig.host.settle(timeout: 5) { rig.host.panel?.rows.first?.comment.hasPrefix("Notes:") == true }
            }
            rig.send()
            let asked = rig.sinks()
            #expect(asked.any("HTTP \(rig.providerHost) body", holds: control),
                    "\(attached): the question went without what it was about: \(asked.entries.map(\.sink))")
            #expect(Self.leaks(asked, of: sentinel.value).isEmpty, "\(attached): the request itself sent it (not this finding)")
            let mark = rig.mark()
            rig.host.press(KeyEvent(keyCode: VirtualKey.returnKey, characters: "\r", modifiers: .command))
            rig.host.press(AskRowsRig.optionDigit(1))
            rig.wait(0.2)
            let handedOn = rig.sinks(after: mark)
            let sink = destination == .claudeCode ? "hand-off" : destination == .gemini ? "pasteboard" : "opened"
            #expect(handedOn.entries.contains { $0.sink == sink && Self.holds($0.text, control) },
                    "\(attached) → \(destination): what the question was about wasn't handed on: \(handedOn.entries.map(\.sink))")
            let leaks = Self.leaks(handedOn, of: sentinel.value)
            #expect(leaks.isEmpty, "\(attached) → \(destination): the hidden phrase was handed on in clear: \(leaks)")
        }
    }

    // MARK: - 3. A launch waiting for the page

    /// Where `@agent` starts the agent: Terminal, or in the background (`Config.claudeInBackground`).
    enum Launch: String, CaseIterable, CustomTestStringConvertible, Sendable {
        case terminal, background
        var testDescription: String { rawValue }
        /// The rig's sink for it.
        var sink: String { self == .terminal ? "terminal" : "background agent" }
    }

    /// A browser's page for `@agent` (`SessionServices.page`) whose read waits until `release` (or 10 seconds).
    final class HeldPage: @unchecked Sendable {
        let context: PageContext
        let held: Bool
        private let gate = DispatchSemaphore(value: 0)

        init(_ context: PageContext, held: Bool = true) {
            (self.context, self.held) = (context, held)
        }

        func release() { gate.signal() }

        var source: (String?) -> PageSource? {
            let (context, held, gate) = (context, held, gate)
            return { _ in
                PageSource(wake: {}, release: {}) {
                    {
                        if held { _ = gate.wait(timeout: .now() + 10) }
                        return context
                    }
                }
            }
        }
    }

    /// A rig whose agent starts as `launch` says, with `page` the page in front.
    static func agentRig(_ launch: Launch, page: HeldPage, words: [String] = []) -> ESRig {
        let rig = ESRig(words: words, app: ESRig.editor)
        rig.host.session.services.page = page.source
        if launch == .background { rig.edit { $0.claudeInBackground = true } }
        return rig
    }

    /// `@agent <prompt>` and ⏎.
    static func submitAgent(_ rig: ESRig, _ prompt: String) {
        rig.pick("agent")
        rig.host.type(prompt)
        rig.host.press(FakeHost.enter)
    }

    /// The review's case: `@agent` submitted in a field not told yet (the shell's answer still on its way), the page
    /// read slowly; the answer comes in meanwhile, for that same field: a password field. The prompt must not go.
    @Test(arguments: Launch.allCases)
    func aLaunchWaitingForThePageDoesNotStartOnceItsFieldIsToldAPasswordField(_ launch: Launch) async {
        await withInterfaceLanguage("en") {
            let page = HeldPage(PageContext(url: "https://example.com/build/7", title: "Build 7", visible: "Step 3 failed"))
            let rig = Self.agentRig(launch, page: page)
            // A password field, the shell's answer for it (asked as it took the focus) held back: not told yet.
            rig.host.passwordField = true
            rig.host.fieldReadsWait = true
            let control = Self.control()
            Self.submitAgent(rig, "\(control) fix it")
            #expect(!rig.host.session.nothingLeavesDevice(), "\(launch): the field was already told a password field")
            #expect(rig.host.session.waitsForPage, "\(launch): no page asked for: \(rig.host.session.notice ?? "-")")
            let focus = rig.host.session.fieldSession
            rig.host.answerFieldReads()  // the answer for this field comes in: a password field
            #expect(rig.host.session.fieldSession == focus && rig.host.session.nothingLeavesDevice(),
                    "\(launch): the field wasn't told a password field (the case is wrong)")
            page.release()
            rig.host.settle(timeout: 5) { !rig.host.session.waitsForPage }
            rig.wait(0.3)
            let started = rig.sinks().entries.filter { $0.sink == launch.sink }.map(\.text)
            #expect(!started.contains { ESScan.holds($0, control) },
                    "\(launch): the prompt written in a password field went to the agent: \(started)")
        }
    }

    /// The control: the focus moves to another field, an ordinary one, while the page is read: the agent still starts
    /// with the prompt (a launch outlives the field it was written in, `InputSession.waitsForPage`).
    @Test(arguments: Launch.allCases)
    func aLaunchWaitingForThePageStillStartsAfterAnOrdinaryFocusChange(_ launch: Launch) async {
        await withInterfaceLanguage("en") {
            let page = HeldPage(PageContext(url: "https://example.com/build/7", title: "Build 7", visible: "Step 3 failed"))
            let rig = Self.agentRig(launch, page: page)
            let control = Self.control()
            Self.submitAgent(rig, "\(control) fix it")
            #expect(rig.host.session.waitsForPage, "\(launch): no page asked for: \(rig.host.session.notice ?? "-")")
            rig.host.focus()  // another field takes the focus
            rig.host.send(.passwordField(false, focus: rig.host.session.fieldSession))  // told none
            page.release()
            rig.host.settle(timeout: 5) { !rig.host.session.waitsForPage }
            rig.host.settle(timeout: 2) { rig.sinks().any(launch.sink, holds: control) }
            let sinks = rig.sinks()
            #expect(sinks.any(launch.sink, holds: control), "\(launch): the agent didn't start: \(sinks.entries.map(\.sink))")
        }
    }

    // MARK: - 4. The page an agent takes along

    /// What the page holds that is hidden.
    enum PageSecret: String, CaseIterable, CustomTestStringConvertible, Sendable {
        case hiddenWord, apiKey, hiddenPhraseOverLines
        var testDescription: String { rawValue }
        var sentinel: ESSentinel {
            switch self {
            case .hiddenWord: ESSentinel.make(.hiddenWord, .plain)
            case .apiKey: ESSentinel.make(.apiKey, .plain)
            case .hiddenPhraseOverLines: ESSentinel.make(.hiddenWord, .splitLines)
            }
        }
        var placeholder: String { self == .apiKey ? "[KEY_1]" : "[ITEM_1]" }
    }

    /// `@agent` in a browser with a page whose text holds a hidden value: the agent (in Terminal, or in the background)
    /// gets the page, the value as its placeholder, and nothing leaves with the value.
    @Test(arguments: Launch.allCases, PageSecret.allCases)
    func theAgentsPageLeavesWithItsHiddenValuesAsPlaceholders(_ launch: Launch, _ secret: PageSecret) async {
        await withInterfaceLanguage("en") {
            let sentinel = secret.sentinel
            let (control, onPage) = (Self.control(), Self.control())
            let page = HeldPage(PageContext(url: "https://example.com/build/7", title: "Build 7",
                                            visible: "Step 3 failed: \(onPage) \(sentinel.planted) in build 7"), held: false)
            let rig = Self.agentRig(launch, page: page, words: sentinel.words)
            Self.submitAgent(rig, "\(control) fix it")
            rig.host.settle(timeout: 5) { !rig.host.session.waitsForPage && rig.sinks().any(launch.sink, holds: control) }
            rig.wait(0.2)
            let sinks = rig.sinks()
            let started = sinks.entries.filter { $0.sink == launch.sink }.map(\.text)
            #expect(started.count == 1 && started.allSatisfy { ESScan.holds($0, control) && ESScan.holds($0, onPage) },
                    "\(launch) × \(secret): the agent didn't get the prompt with the page: \(sinks.entries.map(\.sink))")
            #expect(started.allSatisfy { $0.contains(secret.placeholder) }, "\(launch) × \(secret): no placeholder: \(started)")
            let leaks = sinks.leaks(of: sentinel.value, ignoring: Self.ownStores)
            #expect(leaks.isEmpty, "\(launch) × \(secret): the page's hidden value left: \(leaks)")
        }
    }
}

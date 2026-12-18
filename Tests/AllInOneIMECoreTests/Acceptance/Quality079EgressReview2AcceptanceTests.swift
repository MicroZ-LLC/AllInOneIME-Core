import Foundation
import Testing
@testable import AllInOneIMECore
import AllInOneIMETestSupport

// The second review of 0.7.9/egress-sentinel (at 67adb31) and the maintainer's items on it, each reproduced end to end
// through a real `InputSession` (the sentinel's rig, Quality079EgressSentinelRig.swift, and the first review's helpers,
// Quality079EgressReviewAcceptanceTests.swift, used as they are) and, where the finding names one, at the function it
// points at. Written by a separate test author (AGENTS.md rule 11).
//
// 1. A launch waiting for the page (`@agent` in Terminal or in the background) and the field it was written in: the
//    shell's answer for that field, asked as it took the focus, comes in after the focus moved to an ordinary field,
//    before the page. A password field: the launch must not start (`passwordFieldTold` drops an answer for a field the
//    focus left, so `withholdLaunches` never hears it). None: it starts (the control).
// A. `@reply` waiting for the page (`readPageContext`: only with the window in front switched off, `Features.frontContext`,
//    the one configuration where `@reply` takes the page) behaves as `@agent` does (the maintainer's decision): told a
//    password field meanwhile, its own field or after the focus moved, nothing goes to the AI; told none, it goes.
// 2. The page's address goes to the agent as the page has it (`PageContext.prompt`'s `<page url=…>`): a hidden phrase in
//    it written as an address writes it ("%20" or "+" between the words, a Chinese word percent-encoded) isn't found and
//    leaves in clear; the scan reads the address decoded, as whoever opens it does.
// N1. The same, in an address nested in the page's (a sign-in page's `continue=`, `returnTo=`): one decoding reads
//    "q=orion+research" two levels down (the "+", written "%2B", taken as written) or "Orion%20Research" ("%2520"), so
//    the phrase leaves in clear; it is read as each page the address leads to reads it, up to three levels down, and
//    hidden where it is written. The control: one level (found today), and "%2B" meant as a plus with no hidden phrase,
//    left as it is.
// 3. A key with a known prefix wrapped over a line break, neither line a key alone ("sk-" and 12 characters, then 12):
//    autocomplete sends it with the caret between the lines, and it isn't found in one text either (`Redaction.find`
//    wraps cards, phones and the user's words over one line break, no key): the same gap, two places.
// B. Three hidden phrases, overlapping, around the caret ("W A" before it, "A B C" and "B C" across it): read as one text,
//    the longest ("A B C") wins over the two others (`Redaction.find`), but `Egress.hide` drops it as it would cut "W A",
//    which the text before the caret hides alone; nothing found across the caret is left, and "B C" goes in clear.
// 4. A conversation too long for a web address as shown, short enough once its hidden values are placeholders: it went
//    by the clipboard, the bare address opened; now the length is measured after hiding, and it goes in the address.
// C. The password sentinel's generator (`ESSentinel.make` for a field's text) drew from ten letters, two of them vowels:
//    typed in English, most draws had six consonants in a row (or a letter three times) and the learned-words rule
//    (`EnglishWords.looksRandom`) refused them, so `ordinaryFieldSendsItsText(.learnedWords)` failed at random. The
//    generator now makes syllables; this suite draws it 200 times through the rule.

@Suite(.serialized)
struct Quality079EgressReview2AcceptanceTests {
    typealias Review = Quality079EgressReviewAcceptanceTests

    // MARK: - 1 and A. A launch waiting for the page, and what its field is told

    /// What waits for the page: `@agent` in Terminal, in the background, or `@reply` (its answer from the provider).
    enum Pending: String, CaseIterable, CustomTestStringConvertible, Sendable {
        case agentInTerminal, agentInBackground, reply
        var testDescription: String { rawValue }

        /// The rig's sink it leaves by.
        func sink(_ rig: ESRig) -> String {
            switch self {
            case .agentInTerminal: "terminal"
            case .agentInBackground: "background agent"
            case .reply: "HTTP \(rig.providerHost) body"
            }
        }

        /// The window in front switched off for `@reply` (the only way it takes the page); as it ships for `@agent`.
        var frontContext: Bool? { self == .reply ? false : nil }
    }

    /// A rig where `pending` waits for `page`.
    static func rig(_ pending: Pending, page: Review.HeldPage) -> ESRig {
        switch pending {
        case .agentInTerminal: return Review.agentRig(.terminal, page: page)
        case .agentInBackground: return Review.agentRig(.background, page: page)
        case .reply:
            let rig = ESRig(app: ESRig.chatApp)
            rig.host.session.services.page = page.source
            return rig
        }
    }

    /// `@agent <prompt>` or `@reply <prompt>`, and ⏎.
    static func submit(_ pending: Pending, _ rig: ESRig, _ prompt: String) {
        rig.pick(pending == .reply ? "reply" : "agent")
        rig.host.type(prompt)
        rig.host.press(FakeHost.enter)
    }

    static func page() -> Review.HeldPage {
        Review.HeldPage(PageContext(url: "https://example.com/build/7", title: "Build 7", visible: "Step 3 failed"))
    }

    /// The review's case: submitted in a field not told yet, the page read slowly; the focus moves to an ordinary field
    /// (told none); then the answer for the field it was written in comes in, asked as that field took the focus:
    /// `passwordField`. Then the page. A password field: nothing leaves (1, A); none: it starts (the control).
    @Test(arguments: Pending.allCases, [true, false])
    func aLaunchWaitingForThePageGoesByWhatItsOwnFieldIsToldAfterTheFocusMoved(_ pending: Pending, _ passwordField: Bool) async {
        await withInterfaceLanguage("en") {
            Features.$frontContextInTests.withValue(pending.frontContext) {
                let page = Self.page()
                let rig = Self.rig(pending, page: page)
                rig.host.passwordField = passwordField
                rig.host.fieldReadsWait = true  // the shell's answer for this field, asked at its focus, held back
                let control = Review.control()
                Self.submit(pending, rig, "\(control) fix it")
                let sink = pending.sink(rig)
                #expect(!rig.sinks().any(sink, holds: control), "\(pending): went before the page was in")
                #expect(rig.host.session.waitsForPage, "\(pending): no page asked for: \(rig.host.session.notice ?? "-")")
                let written = rig.host.session.fieldSession
                // Another field takes the focus, an ordinary one, and is told so.
                rig.host.passwordField = false
                rig.host.focus()
                let other = rig.host.session.fieldSession
                rig.host.send(.passwordField(false, focus: other))
                #expect(other != written && !rig.host.session.nothingLeavesDevice(), "\(pending): the focus didn't move (the case is wrong)")
                // The field it was written in: its answer comes in only now, then the page.
                rig.host.answerFieldReads()
                page.release()
                rig.host.settle(timeout: 5) { !rig.host.session.waitsForPage }
                if passwordField { rig.wait(0.3) } else { rig.host.settle(timeout: 3) { rig.sinks().any(sink, holds: control) } }
                let sinks = rig.sinks()
                if passwordField {
                    let went = sinks.entries.filter { $0.sink.hasPrefix(sink) && ESScan.holds($0.text, control) }.map { "\($0.sink): \($0.text.prefix(160))" }
                    #expect(went.isEmpty, "\(pending): written in a password field, it went once the page was in: \(went)")
                } else {
                    #expect(sinks.any(sink, holds: control), "\(pending): written in an ordinary field, it didn't go: \(sinks.entries.map(\.sink))")
                }
            }
        }
    }

    /// A: `@reply` waiting for the page, its field (which keeps the focus) told meanwhile: a password field, nothing goes
    /// to the AI and the panel doesn't wait for an answer that won't come; none, it goes (the control). (`@agent`'s:
    /// `Quality079EgressReviewAcceptanceTests.aLaunchWaitingForThePageDoesNotStartOnceItsFieldIsToldAPasswordField`.)
    @Test(arguments: [true, false])
    func aReplyWaitingForThePageGoesByWhatItsFieldIsToldMeanwhile(_ passwordField: Bool) async {
        await withInterfaceLanguage("en") {
            Features.$frontContextInTests.withValue(false) {
                let page = Self.page()
                let rig = Self.rig(.reply, page: page)
                rig.host.passwordField = passwordField
                rig.host.fieldReadsWait = true
                let control = Review.control()
                Self.submit(.reply, rig, "\(control) fix it")
                let sink = Pending.reply.sink(rig)
                #expect(!rig.host.session.nothingLeavesDevice(), "the field was already told a password field")
                #expect(rig.host.session.waitsForPage, "no page asked for: \(rig.host.session.notice ?? "-")")
                let focus = rig.host.session.fieldSession
                rig.host.answerFieldReads()  // the answer for this field comes in
                #expect(rig.host.session.fieldSession == focus && rig.host.session.nothingLeavesDevice() == passwordField,
                        "the field wasn't told what it is (the case is wrong)")
                page.release()
                rig.host.settle(timeout: 5) { !rig.host.session.waitsForPage }
                if passwordField { rig.wait(0.3) } else { rig.host.settle(timeout: 3) { rig.sinks().any(sink, holds: control) } }
                let sinks = rig.sinks()
                if passwordField {
                    let went = sinks.entries.filter { $0.sink.hasPrefix(sink) && ESScan.holds($0.text, control) }.map { "\($0.sink): \($0.text.prefix(160))" }
                    #expect(went.isEmpty, "written in a password field, @reply went to the AI once the page was in: \(went)")
                    #expect(!rig.busy, "the panel still waits for an answer: \(rig.host.session.notice ?? "-")")
                } else {
                    #expect(sinks.any(sink, holds: control), "written in an ordinary field, @reply didn't go: \(sinks.entries.map(\.sink))")
                }
            }
        }
    }

    // MARK: - 2. A hidden phrase in the page's address

    /// How the address writes the hidden value.
    enum AddressForm: String, CaseIterable, CustomTestStringConvertible, Sendable {
        /// "Zorquil…%20Vexmar…" in the query.
        case percentEncodedSpace
        /// "Zorquil…+Vexmar…" in the query (a search engine's form encoding).
        case plusForSpace
        /// A Chinese hidden word, percent-encoded UTF-8 in the path.
        case percentEncodedChinese
        var testDescription: String { rawValue }

        /// The hidden value (the user's hidden words: it alone) and the page's address holding it, in small letters as
        /// typed into a search box (a hidden phrase is found in any case). (In capitals, "q=Zorquil…+Vexmar…" would be
        /// hidden whole by the key detector, a run of key characters in both cases: not what this is about.)
        func make() -> (value: String, url: String) {
            let made = makeWritten()
            return (made.value, made.url)
        }

        /// `make`, and the value as the address writes it: what is hidden, as written ("zorquil…%20vexmar…", "%E4…").
        func makeWritten() -> (value: String, url: String, written: String) {
            switch self {
            case .percentEncodedSpace, .plusForSpace:
                let (first, second) = ("Zorquil" + ESSentinel.letters(4), "Vexmar" + ESSentinel.letters(4))
                let space = self == .plusForSpace ? "+" : "%20"
                let query = (first + space + second).lowercased()
                return (first + " " + second, "https://www.example.com/search?q=\(query)&page=2", query)
            case .percentEncodedChinese:
                var generator = SystemRandomNumberGenerator()
                let word = String((0..<4).map { _ in Character(UnicodeScalar(0x4E00 + UInt32(generator.next() % 0x51A5))!) })
                let path = word.addingPercentEncoding(withAllowedCharacters: .urlPathAllowed)!
                return (word, "https://example.com/wiki/\(path)?from=7", path)
            }
        }
    }

    /// `@agent` in a browser whose page's address holds a hidden value as an address writes it: the agent gets the
    /// prompt with the page, and the value can't be read in anything that left (the address decoded too).
    @Test(arguments: Review.Launch.allCases, AddressForm.allCases)
    func aHiddenValueInThePagesAddressDoesNotLeaveInClear(_ launch: Review.Launch, _ form: AddressForm) async {
        await withInterfaceLanguage("en") {
            let (value, url) = form.make()
            let (control, onPage) = (Review.control(), Review.control())
            let page = Review.HeldPage(PageContext(url: url, title: "Results", visible: "Results: \(onPage) in build 7"), held: false)
            let rig = Review.agentRig(launch, page: page, words: [value])
            Review.submitAgent(rig, "\(control) fix it")
            rig.host.settle(timeout: 5) { !rig.host.session.waitsForPage && rig.sinks().any(launch.sink, holds: control) }
            rig.wait(0.2)
            let sinks = rig.sinks()
            let started = sinks.entries.filter { $0.sink == launch.sink }.map(\.text)
            #expect(started.count == 1 && started.allSatisfy { ESScan.holds($0, control) && ESScan.holds($0, onPage) },
                    "\(launch) × \(form): the agent didn't get the prompt with the page: \(sinks.entries.map(\.sink))")
            let leaks = sinks.leaks(of: value, ignoring: Review.ownStores)
            let addresses = started.flatMap { $0.components(separatedBy: "\n").filter { $0.contains("<page url=") } }
            #expect(leaks.isEmpty, "\(launch) × \(form): the hidden value left in the page's address: \(addresses); \(leaks)")
        }
    }

    // MARK: - N1. A hidden phrase in an address nested in the page's address

    /// The page's address as a sign-in or redirect page has it: the address holding the hidden value (`AddressForm`,
    /// `levels` 1: the cases above) put in another's query (`continue=`, `next=`), percent-encoded once more at each
    /// level as a value in a query is ("%" as "%25": "%20" reads "%2520" one level up; "+" as "%2B").
    struct NestedAddress: CustomTestStringConvertible, Sendable {
        let form: AddressForm
        let levels: Int
        var testDescription: String { "\(form) \(levels) level\(levels == 1 ? "" : "s") down" }

        /// Each form at one level (found today: the control), two and three.
        static let all = AddressForm.allCases.flatMap { form in (1...3).map { NestedAddress(form: form, levels: $0) } }

        /// The addresses the one below is put in, from the innermost out.
        static let outer = ["https://accounts.example.com/login?continue=", "https://sso.example.com/start?next="]

        /// `text` as a value in a query: all but ASCII letters, digits and "-._~" percent-encoded.
        static func queryValue(_ text: String) -> String {
            text.addingPercentEncoding(withAllowedCharacters: CharacterSet(charactersIn:
                "ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789-._~"))!
        }

        /// The hidden value, the page's address, and the value as that address writes it (percent-encoding is one
        /// character at a time: the value's run, encoded `levels - 1` times more).
        func make() -> (value: String, url: String, written: String) {
            let made = form.makeWritten()
            var (url, written) = (made.url, made.written)
            for level in 1..<levels {
                url = Self.outer[level - 1] + Self.queryValue(url) + "&hl=en"
                written = Self.queryValue(written)
            }
            return (made.value, url, written)
        }
    }

    /// Whether `value` can be read in `text` by whoever follows an address in it to the page it leads to, and on: each
    /// run without a space, quote or angle bracket that holds "%" or "+", decoded again and again ("+" a space, "%XX" a
    /// byte) up to four times, each reading as `ESScan.holds` reads (it decodes once).
    static func holdsNested(_ text: String, _ value: String) -> Bool {
        if ESScan.holds(text, value) { return true }
        for run in text.components(separatedBy: CharacterSet(charactersIn: " \t\r\n\"'<>")) where run.contains("%") || run.contains("+") {
            var reading = run
            for _ in 0..<4 {
                guard let next = reading.replacingOccurrences(of: "+", with: " ").removingPercentEncoding, next != reading else { break }
                reading = next
                if ESScan.holds(reading, value) { return true }
            }
        }
        return false
    }

    /// `@agent` in a browser whose page's address holds the hidden value in an address nested in it, one to three
    /// levels down: the agent gets the prompt with the page, and the value can't be read in anything that left, the
    /// address decoded as each page it leads to decodes its own.
    @Test(arguments: Review.Launch.allCases, NestedAddress.all)
    func aHiddenValueInAnAddressNestedInThePagesAddressDoesNotLeaveInClear(_ launch: Review.Launch, _ nested: NestedAddress) async {
        await withInterfaceLanguage("en") {
            let (value, url, _) = nested.make()
            // The premise: one decoding reads the value at one level only; following the address, at every level.
            #expect(ESScan.holds(url, value) == (nested.levels == 1) && Self.holdsNested(url, value), "the premise: \(url)")
            let (control, onPage) = (Review.control(), Review.control())
            let page = Review.HeldPage(PageContext(url: url, title: "Sign in", visible: "Sign in: \(onPage) to continue"), held: false)
            let rig = Review.agentRig(launch, page: page, words: [value])
            Review.submitAgent(rig, "\(control) fix it")
            rig.host.settle(timeout: 5) { !rig.host.session.waitsForPage && rig.sinks().any(launch.sink, holds: control) }
            rig.wait(0.2)
            let sinks = rig.sinks()
            let started = sinks.entries.filter { $0.sink == launch.sink }.map(\.text)
            #expect(started.count == 1 && started.allSatisfy { ESScan.holds($0, control) && ESScan.holds($0, onPage) },
                    "\(launch) × \(nested): the agent didn't get the prompt with the page: \(sinks.entries.map(\.sink))")
            let leaks = sinks.entries.filter { entry in !Review.ownStores.contains { entry.sink.hasPrefix($0) } && Self.holdsNested(entry.text, value) }
                .map { "\($0.sink): \($0.text.prefix(160))" }
            let addresses = started.flatMap { $0.components(separatedBy: "\n").filter { $0.contains("<page url=") } }
            #expect(leaks.isEmpty, "\(launch) × \(nested): the hidden value left in the page's address: \(addresses); \(leaks)")
        }
    }

    /// At `Redaction.find` and `Egress.check`: the value is found where the nested address writes it (its run alone,
    /// "zorquil…%252Bvexmar…" three levels down), hidden there, the rest of the address as it was.
    @Test(arguments: NestedAddress.all)
    func aHiddenValueInANestedAddressIsFoundWhereItIsWritten(_ nested: NestedAddress) {
        let (value, url, written) = nested.make()
        Self.expectHiddenWhereWritten("Open \(url) to continue", words: [value], written: written, "\(nested)")
    }

    /// The reviewer's addresses (N1), the hidden phrase "Orion Research": two levels down, the "+" written "%2B" (one
    /// decoding reads "orion+research", the "+" as written) and the "%20" written "%2520" (one decoding reads
    /// "Orion%20Research"); three levels down; and both at one level, found today (the control).
    @Test(arguments: [
        ("https://accounts.example.com/login?continue=https%3A%2F%2Fapp.example.com%2Fsearch%3Fq%3Dorion%2Bresearch", "orion%2Bresearch"),
        ("https://app.example.com/signin?returnTo=%2Fsearch%3Fq%3DOrion%2520Research", "Orion%2520Research"),
        ("https://sso.example.com/start?next=https%3A%2F%2Faccounts.example.com%2Flogin%3Fcontinue%3Dhttps%253A%252F%252F"
            + "app.example.com%252Fsearch%253Fq%253Dorion%252Bresearch", "orion%252Bresearch"),
        ("https://sso.example.com/start?next=%2Fsignin%3FreturnTo%3D%252Fsearch%253Fq%253DOrion%252520Research", "Orion%252520Research"),
        ("https://app.example.com/search?q=orion+research", "orion+research"),
        ("https://app.example.com/search?q=Orion%20Research", "Orion%20Research"),
    ])
    func theReviewersNestedAddressesHideThePhraseWhereItIsWritten(_ url: String, _ written: String) {
        Self.expectHiddenWhereWritten("Open \(url) to continue", words: ["Orion Research"], written: written, url)
    }

    /// `text` holds one of `words`, written `written` in an address: `Redaction.find` finds that run and nothing else,
    /// and `Egress.check` sends `text` with that run a placeholder, nothing else changed, the value unreadable at any level.
    static func expectHiddenWhereWritten(_ text: String, words: [String], written: String, _ label: String) {
        let settings = RedactionSettings(enabled: true, customWords: words)
        let ns = text as NSString
        let found = Redaction.find(text, settings: settings).map { "\($0.kind.rawValue) \(ns.substring(with: $0.range))" }
        #expect(found == ["ITEM \(written)"], "\(label): found \(found)")
        let sent = Egress.check([text], to: .provider, settings: settings).sent([text]) ?? []
        let shown = sent.map { $0.replacingOccurrences(of: #"\[ITEM_\d+\]"#, with: written, options: .regularExpression) }
        #expect(sent.count == 1 && shown == [text] && !words.contains { holdsNested(sent.joined(), $0) }, "\(label): sent \(sent)")
    }

    /// The control: addresses with "%2B" meant as a plus ("2+2", "c++", one level down too), one of them nesting an
    /// address with half the phrase; the hidden phrase "Orion Research" in none.
    static let plusAddresses = [
        "https://calc.example.com/eval?expr=2%2B2%3D4&lang=c%2B%2B",
        "https://accounts.example.com/login?continue=https%3A%2F%2Fapp.example.com%2Fsearch%3Fq%3Dorion%2Bnebula%26tag%3Dc%252B%252B",
    ]

    /// Nothing found in them, each sent as it is (`Redaction.find`, `Egress.check`).
    @Test(arguments: plusAddresses)
    func anAddressWithAnEncodedPlusMeantAsAPlusIsLeftAsItIs(_ url: String) {
        let text = "Open \(url) to continue"
        let settings = RedactionSettings(enabled: true, customWords: ["Orion Research"])
        let ns = text as NSString
        let found = Redaction.find(text, settings: settings).map { "\($0.kind.rawValue) \(ns.substring(with: $0.range))" }
        #expect(found.isEmpty, "\(url): found \(found)")
        #expect(Egress.check([text], to: .provider, settings: settings).sent([text]) == [text], "\(url)")
    }

    /// End to end: the page's address goes to the agent as the page has it (XML-escaped in its attribute).
    @Test(arguments: Review.Launch.allCases, plusAddresses)
    func anAddressWithAnEncodedPlusMeantAsAPlusGoesToTheAgentAsItIs(_ launch: Review.Launch, _ url: String) async {
        await withInterfaceLanguage("en") {
            let control = Review.control()
            let page = Review.HeldPage(PageContext(url: url, title: "Sign in", visible: "Sign in to continue"), held: false)
            let rig = Review.agentRig(launch, page: page, words: ["Orion Research"])
            Review.submitAgent(rig, "\(control) fix it")
            rig.host.settle(timeout: 5) { !rig.host.session.waitsForPage && rig.sinks().any(launch.sink, holds: control) }
            let started = rig.sinks().entries.filter { $0.sink == launch.sink }.map(\.text)
            let attribute = "<page url=\"\(url.replacingOccurrences(of: "&", with: "&amp;"))\""
            let addresses = started.flatMap { $0.components(separatedBy: "\n").filter { $0.contains("<page url=") } }
            #expect(started.count == 1 && started.allSatisfy { $0.contains(attribute) },
                    "\(launch): the address didn't go as the page has it: \(addresses)")
        }
    }

    // MARK: - 3. A key wrapped over a line break

    /// "sk-" and a body of 24 letters and digits, cut after its 12th: `first` ends the line ("sk-" and 12, 15 characters),
    /// `second` starts the next (12). Neither is a key the detectors find alone (a run of key characters is 20 or more).
    static func wrappedKey() -> (value: String, first: String, second: String) {
        let body = ESSentinel.alphanumerics(11) + "q" + ESSentinel.alphanumerics(12)  // the line ends with a letter typed
        return ("sk-" + body, "sk-" + body.prefix(12), String(body.suffix(12)))
    }

    /// At `Egress.check`, the texts as autocomplete gives them (the line break with the text after the caret): the key
    /// must not go, though neither text holds it alone.
    @Test func aKeyWrappedAcrossTheCaretIsHiddenThoughNeitherSideHoldsOne() {
        let key = Self.wrappedKey()
        let texts = ["Use key \(key.first)", "\n\(key.second) for staging"]
        let settings = RedactionSettings(enabled: true)
        for text in texts {
            #expect(Egress.check([text], to: .provider, settings: settings).hiddenCount == 0, "the premise: \(text) hides something alone")
        }
        let sent = Egress.check(texts, to: .provider, settings: settings).sent(texts) ?? []
        #expect(sent.count == texts.count, "\(sent)")
        #expect(!ESScan.holds(sent.joined(), key.value), "the wrapped key went: \(sent)")
    }

    /// The same key wrapped in one text: hidden too (cards, phones and the user's words are, over one line break), so
    /// that the caret makes no difference.
    @Test func aKeyWrappedOverALineBreakInOneTextIsHidden() {
        let key = Self.wrappedKey()
        let text = "Use key \(key.first)\n\(key.second) for staging"
        let sent = Egress.check([text], to: .provider, settings: RedactionSettings(enabled: true)).sent([text]) ?? []
        #expect(!ESScan.holds(sent.joined(), key.value), "the wrapped key went: \(sent)")
    }

    /// End to end: the caret right after the key's first line (its last character just typed), the next line its rest.
    @Test func autocompleteHidesAKeyWrappedAcrossTheCaret() async {
        await withInterfaceLanguage("en") {
            let key = Self.wrappedKey()
            let rig = ESRig(autocomplete: true, app: ESRig.chatApp)
            let control = Review.control()
            let line = "Use key \(key.first)"
            let head = "Note \(control) \(line.dropLast())"
            rig.host.document = head + "\n" + key.second + " for staging"
            rig.host.caretOffset = (head as NSString).length
            rig.wait(0.2)
            rig.host.type(String(line.last!))
            #expect(rig.host.document == "Note \(control) \(line)\n\(key.second) for staging", "\(rig.host.document)")
            rig.pauseEnds()
            let sinks = rig.sinks()
            #expect(sinks.any("HTTP \(rig.providerHost) body", holds: control),
                    "autocomplete asked nothing (the control word reached no request): \(sinks.entries.map(\.sink))")
            let leaks = sinks.leaks(of: key.value)
            #expect(leaks.isEmpty, "the wrapped key left with autocomplete's request: \(leaks)")
        }
    }

    // MARK: - B. Three overlapping hidden phrases around the caret

    /// Four words; the hidden phrases "W A" (before the caret), "A B C" and "B C" (across it: "A B" before it, "C" first
    /// on the next line).
    struct Overlapping {
        let w = "Kestrel" + ESSentinel.letters(4), a = "Zorquil" + ESSentinel.letters(4)
        let b = "Vexmar" + ESSentinel.letters(4), c = "Quorlan" + ESSentinel.letters(4)
        var phrases: [String] { ["\(w) \(a)", "\(a) \(b) \(c)", "\(b) \(c)"] }
    }

    /// At `Egress.check` (`Egress.hide`): none of the three can be read in what is sent; "B C" went whole.
    @Test func threeOverlappingHiddenPhrasesAcrossTheCaretLeaveNoneInClear() {
        let words = Overlapping()
        let texts = ["Note \(words.w) \(words.a) \(words.b)", "\n\(words.c) end"]
        let settings = RedactionSettings(enabled: true, customWords: words.phrases)
        let sent = Egress.check(texts, to: .provider, settings: settings).sent(texts) ?? []
        #expect(sent.count == texts.count, "\(sent)")
        for phrase in words.phrases {
            #expect(!ESScan.holds(sent.joined(), phrase), "\"\(phrase)\" went: \(sent)")
        }
    }

    /// End to end: the caret right after "B", "C" first on the next line.
    @Test func autocompleteSendsNoneOfThreeOverlappingHiddenPhrasesAroundTheCaret() async {
        await withInterfaceLanguage("en") {
            let words = Overlapping()
            let rig = ESRig(words: words.phrases, autocomplete: true, app: ESRig.chatApp)
            let control = Review.control()
            let line = "\(words.w) \(words.a) \(words.b)"
            let head = "Note \(control) \(line.dropLast())"
            rig.host.document = head + "\n\(words.c) end"
            rig.host.caretOffset = (head as NSString).length
            rig.wait(0.2)
            rig.host.type(String(line.last!))
            rig.pauseEnds()
            let sinks = rig.sinks()
            #expect(sinks.any("HTTP \(rig.providerHost) body", holds: control),
                    "autocomplete asked nothing (the control word reached no request): \(sinks.entries.map(\.sink))")
            for phrase in words.phrases {
                let leaks = sinks.leaks(of: phrase)
                #expect(leaks.isEmpty, "\"\(phrase)\" left with autocomplete's request: \(leaks)")
            }
        }
    }

    // MARK: - 4. Too long for the address as shown

    /// A phrase of four hidden words (52 characters in an address), 90 times in the answer: the conversation is too
    /// long for a web address as shown, and fits once each is a placeholder (12).
    @Test(arguments: [(ChatHandoff.Destination.claudeWeb, "https://claude.ai/new"), (.chatgpt, "https://chatgpt.com/")])
    func aConversationTooLongForTheAddressAsShownStillGoesByTheClipboard(_ destination: ChatHandoff.Destination, _ address: String) async throws {
        try await withInterfaceLanguage("en") {
            let phrase = ["Zorquil", "Vexmar", "Quorlan", "Kestrel"].map { $0 + ESSentinel.letters(4) }.joined(separator: " ")
            let answer = (1...90).map { "Step \($0) of \(phrase) passed." }.joined(separator: " ")
            let rig = ESRig(words: [phrase], answer: answer)
            rig.edit { $0.questionContinueIn = [destination] }
            let control = Review.control()
            rig.pick("question")
            rig.host.type("explain \(control)")
            rig.send()
            try #require(rig.sinks().any("HTTP \(rig.providerHost) body", holds: control), "the question wasn't asked")
            let mark = rig.mark()
            rig.host.press(KeyEvent(keyCode: VirtualKey.returnKey, characters: "\r", modifiers: .command))
            rig.host.press(AskRowsRig.optionDigit(1))
            rig.wait(0.2)
            let handedOn = rig.sinks(after: mark)
            let opened = handedOn.entries.filter { $0.sink == "opened" }.map(\.text)
            let copied = handedOn.entries.filter { $0.sink == "pasteboard" }.map(\.text)
            // The conversation as it went: in the address (`?q=`) or on the clipboard.
            let inAddress = opened.compactMap { URLComponents(string: $0)?.queryItems?.first { $0.name == "q" }?.value }.first
            let sent = try #require(inAddress ?? copied.first, "\(destination): nothing handed on: \(handedOn.entries.map(\.sink))")
            #expect(sent.contains(control) && !ESScan.holds(sent, phrase), "\(destination): \(sent.prefix(300))")
            // The premise: as shown, too long for an address; hidden, short enough.
            let shown = sent.replacingOccurrences(of: #"\[ITEM_\d+\]"#, with: phrase, options: .regularExpression)
            func length(_ text: String) -> Int {
                address.count + 3 + (text.addingPercentEncoding(withAllowedCharacters: ChatHandoff.queryAllowed)?.count ?? 0)
            }
            try #require(length(shown) > ChatHandoff.maxURLLength && length(sent) <= ChatHandoff.maxURLLength,
                         "the premise: \(length(shown)) as shown, \(length(sent)) hidden")
            #expect(opened == [address], "\(destination): too long as shown, it went in the address: \(opened.map { $0.prefix(120) })")
            #expect(copied.count == 1 && copied.first.map { $0.contains(control) && $0.contains("[ITEM_") && !ESScan.holds($0, phrase) } == true,
                    "\(destination): the clipboard doesn't have the conversation, hidden: \(copied.map { $0.prefix(200) })")
        }
    }

    // MARK: - C. The password sentinel is a word the learned-words rule takes

    /// The password field's sentinel, typed in English in lowercase (as `ordinaryFieldSendsItsText(.learnedWords)` types
    /// it), is learnable by the rule the session learns by: 200 draws, none refused.
    @Test func thePasswordSentinelIsAlwaysAWordTheLearnedWordsRuleTakes() {
        let dictionary = EnglishDictionary(["hello", "world", "fine"])  // the rig's
        let refused = (0..<200).map { _ in ESSentinel.make(.passwordField, .plain).planted.lowercased() }
            .filter { !EnglishWords.learnable($0, known: [], dictionary: dictionary, hidden: []) }
        #expect(refused.isEmpty, "\(refused.count) of 200 draws refused, e.g. \(refused.prefix(5))")
    }
}

import Foundation
import Testing
@testable import AllInOneIMECore
import AllInOneIMETestSupport

@Suite(.serialized)
struct Quality079EgressReview2AcceptanceTests {
    typealias Review = Quality079EgressReviewAcceptanceTests

    enum Pending: String, CaseIterable, CustomTestStringConvertible, Sendable {
        case agentInTerminal, agentInBackground, reply
        var testDescription: String { rawValue }

        func sink(_ rig: ESRig) -> String {
            switch self {
            case .agentInTerminal: "terminal"
            case .agentInBackground: "background agent"
            case .reply: "HTTP \(rig.providerHost) body"
            }
        }

        var frontContext: Bool? { self == .reply ? false : nil }
    }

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

    static func submit(_ pending: Pending, _ rig: ESRig, _ prompt: String) {
        rig.pick(pending == .reply ? "reply" : "agent")
        rig.host.type(prompt)
        rig.host.press(FakeHost.enter)
    }

    static func page() -> Review.HeldPage {
        Review.HeldPage(PageContext(url: "https://example.com/build/7", title: "Build 7", visible: "Step 3 failed"))
    }

    @Test(arguments: Pending.allCases, [true, false])
    func aLaunchWaitingForThePageGoesByWhatItsOwnFieldIsToldAfterTheFocusMoved(_ pending: Pending, _ passwordField: Bool) async {
        await withInterfaceLanguage("en") {
            Features.$frontContextInTests.withValue(pending.frontContext) {
                let page = Self.page()
                let rig = Self.rig(pending, page: page)
                rig.host.passwordField = passwordField
                rig.host.fieldReadsWait = true
                let control = Review.control()
                Self.submit(pending, rig, "\(control) fix it")
                let sink = pending.sink(rig)
                #expect(!rig.sinks().any(sink, holds: control), "\(pending): went before the page was in")
                #expect(rig.host.session.waitsForPage, "\(pending): no page asked for: \(rig.host.session.notice ?? "-")")
                let written = rig.host.session.fieldSession
                rig.host.passwordField = false
                rig.host.focus()
                let other = rig.host.session.fieldSession
                rig.host.send(.passwordField(false, focus: other))
                #expect(other != written && !rig.host.session.nothingLeavesDevice(), "\(pending): the focus didn't move (the case is wrong)")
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
                rig.host.answerFieldReads()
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

    enum AddressForm: String, CaseIterable, CustomTestStringConvertible, Sendable {
        case percentEncodedSpace
        case plusForSpace
        case percentEncodedChinese
        var testDescription: String { rawValue }

        func make() -> (value: String, url: String) {
            let made = makeWritten()
            return (made.value, made.url)
        }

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

    struct NestedAddress: CustomTestStringConvertible, Sendable {
        let form: AddressForm
        let levels: Int
        var testDescription: String { "\(form) \(levels) level\(levels == 1 ? "" : "s") down" }

        static let all = AddressForm.allCases.flatMap { form in (1...3).map { NestedAddress(form: form, levels: $0) } }

        static let outer = ["https://accounts.example.com/login?continue=", "https://sso.example.com/start?next="]

        static func queryValue(_ text: String) -> String {
            text.addingPercentEncoding(withAllowedCharacters: CharacterSet(charactersIn:
                "ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789-._~"))!
        }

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

    @Test(arguments: Review.Launch.allCases, NestedAddress.all)
    func aHiddenValueInAnAddressNestedInThePagesAddressDoesNotLeaveInClear(_ launch: Review.Launch, _ nested: NestedAddress) async {
        await withInterfaceLanguage("en") {
            let (value, url, _) = nested.make()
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

    @Test(arguments: NestedAddress.all)
    func aHiddenValueInANestedAddressIsFoundWhereItIsWritten(_ nested: NestedAddress) {
        let (value, url, written) = nested.make()
        Self.expectHiddenWhereWritten("Open \(url) to continue", words: [value], written: written, "\(nested)")
    }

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

    static func expectHiddenWhereWritten(_ text: String, words: [String], written: String, _ label: String) {
        let settings = RedactionSettings(enabled: true, customWords: words)
        let ns = text as NSString
        let found = Redaction.find(text, settings: settings).map { "\($0.kind.rawValue) \(ns.substring(with: $0.range))" }
        #expect(found == ["ITEM \(written)"], "\(label): found \(found)")
        let sent = Egress.check([text], to: .provider, settings: settings).sent([text]) ?? []
        let shown = sent.map { $0.replacingOccurrences(of: #"\[ITEM_\d+\]"#, with: written, options: .regularExpression) }
        #expect(sent.count == 1 && shown == [text] && !words.contains { holdsNested(sent.joined(), $0) }, "\(label): sent \(sent)")
    }

    static let plusAddresses = [
        "https://calc.example.com/eval?expr=2%2B2%3D4&lang=c%2B%2B",
        "https://accounts.example.com/login?continue=https%3A%2F%2Fapp.example.com%2Fsearch%3Fq%3Dorion%2Bnebula%26tag%3Dc%252B%252B",
    ]

    @Test(arguments: plusAddresses)
    func anAddressWithAnEncodedPlusMeantAsAPlusIsLeftAsItIs(_ url: String) {
        let text = "Open \(url) to continue"
        let settings = RedactionSettings(enabled: true, customWords: ["Orion Research"])
        let ns = text as NSString
        let found = Redaction.find(text, settings: settings).map { "\($0.kind.rawValue) \(ns.substring(with: $0.range))" }
        #expect(found.isEmpty, "\(url): found \(found)")
        #expect(Egress.check([text], to: .provider, settings: settings).sent([text]) == [text], "\(url)")
    }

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

    static func wrappedKey() -> (value: String, first: String, second: String) {
        let body = ESSentinel.alphanumerics(11) + "q" + ESSentinel.alphanumerics(12)
        return ("sk-" + body, "sk-" + body.prefix(12), String(body.suffix(12)))
    }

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

    @Test func aKeyWrappedOverALineBreakInOneTextIsHidden() {
        let key = Self.wrappedKey()
        let text = "Use key \(key.first)\n\(key.second) for staging"
        let sent = Egress.check([text], to: .provider, settings: RedactionSettings(enabled: true)).sent([text]) ?? []
        #expect(!ESScan.holds(sent.joined(), key.value), "the wrapped key went: \(sent)")
    }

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

    struct Overlapping {
        let w = "Kestrel" + ESSentinel.letters(4), a = "Zorquil" + ESSentinel.letters(4)
        let b = "Vexmar" + ESSentinel.letters(4), c = "Quorlan" + ESSentinel.letters(4)
        var phrases: [String] { ["\(w) \(a)", "\(a) \(b) \(c)", "\(b) \(c)"] }
    }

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
            let inAddress = opened.compactMap { URLComponents(string: $0)?.queryItems?.first { $0.name == "q" }?.value }.first
            let sent = try #require(inAddress ?? copied.first, "\(destination): nothing handed on: \(handedOn.entries.map(\.sink))")
            #expect(sent.contains(control) && !ESScan.holds(sent, phrase), "\(destination): \(sent.prefix(300))")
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

    @Test func thePasswordSentinelIsAlwaysAWordTheLearnedWordsRuleTakes() {
        let dictionary = EnglishDictionary(["hello", "world", "fine"])
        let refused = (0..<200).map { _ in ESSentinel.make(.passwordField, .plain).planted.lowercased() }
            .filter { !EnglishWords.learnable($0, known: [], dictionary: dictionary, hidden: []) }
        #expect(refused.isEmpty, "\(refused.count) of 200 draws refused, e.g. \(refused.prefix(5))")
    }
}

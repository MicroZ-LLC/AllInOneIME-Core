import Foundation
import Testing
@testable import AllInOneIMECore
import AllInOneIMETestSupport

@Suite(.serialized) struct InlineAnswerRatesTests {
    @Test(arguments: [true, false]) func theAnswerComesUpWhenTheRatesArrive(usedUp: Bool) async {
        await withInterfaceLanguage("en") {
            let r = InlineAnswerMoreKindsTests.rig {
                $0.inlineAnswerPlace = { .init(timeZone: .gmt, region: "CN") }
                $0.currencyRates = CurrencyRatesStore(file: nil) { InlineAnswerMoreKindsTests.rates }
            }
            r.start()
            if usedUp { r.store.cloudFailed(ProviderError.quotaExhausted, uptime: r.clock.now) }
            r.host.type("300 USD")
            #expect(r.host.ghost == nil)
            #expect(r.host.settle(timeout: 10) { r.host.ghost != nil })
            #expect(r.host.ghost == " (≈ ¥2,100)")
            r.take()
            #expect(r.host.document == "300 USD (≈ ¥2,100)")
        }
    }

    @Test(arguments: [true, false]) func whatWasTypedDuringTheDownloadIsAnsweredWhenItEnds(usedUp: Bool) async {
        await withInterfaceLanguage("en") {
            let (opened, gate) = AsyncStream.makeStream(of: Void.self)
            let r = InlineAnswerMoreKindsTests.rig {
                $0.currencyRates = CurrencyRatesStore(file: nil) {
                    for await _ in opened { break }
                    return InlineAnswerMoreKindsTests.rates
                }
            }
            r.start()
            if usedUp { r.store.cloudFailed(ProviderError.quotaExhausted, uptime: r.clock.now) }
            r.host.type("300 USD")
            r.host.type(" to TWD")
            #expect(r.host.ghost == nil)
            gate.yield()
            #expect(r.host.settle(timeout: 10) { r.host.ghost != nil })
            #expect(r.host.ghost == " (≈ NT$9,600)")
        }
    }

    @Test func aSpaceAfterTheAmountKeepsTheConversionAndANamedCurrencyStillFollows() async {
        await withInterfaceLanguage("en") {
            let r = InlineAnswerMoreKindsTests.rig {
                $0.inlineAnswerPlace = { .init(timeZone: .gmt, region: "CN") }
                $0.currencyRates = CurrencyRatesStore(file: nil) { InlineAnswerMoreKindsTests.rates }
            }
            r.start()
            r.host.type("300 USD ")
            #expect(r.host.settle(timeout: 10) { r.host.ghost == "(≈ ¥2,100)" })
            r.host.type("to TWD")
            #expect(r.host.ghost == " (≈ NT$9,600)")
            r.host.type(" ")
            #expect(r.host.ghost == "(≈ NT$9,600)")
            r.take()
            #expect(r.host.document == "300 USD to TWD (≈ NT$9,600)")
        }
    }

    @Test func anAnswerWavedAwayDoesNotComeBackAfterASpace() async {
        await withInterfaceLanguage("en") {
            let r = InlineAnswerSessionTests().rig()
            r.start()
            r.host.type("we walked 5 miles")
            #expect(r.host.ghost == " (8 km)")
            r.host.press(FakeHost.escape)
            r.host.type(" ")
            #expect(r.host.ghost == nil)
        }
    }

    @Test func theKeptTableIsUsedAfterARestartWhileTheSwitchShowsOff() async throws {
        let file = TestScratch.temporary("rates-\(UUID().uuidString)/rates.json"), asked = Locked(initialState: 0)
        try await CurrencyRatesStoreTests.arrives(CurrencyRatesStore(file: file) { InlineAnswerMoreKindsTests.rates })
        await withInterfaceLanguage("en") {
            for hours in [6.0, 48] {
                let r = InlineAnswerSessionTests().rig(change: { $0.cloudAutocompleteMac = nil }) {
                    $0.currencyRates = CurrencyRatesStore(file: file, now: { Platform.current.clock.now.addingTimeInterval(hours * 3600) }) {
                        asked.withLock { $0 += 1 }
                        return InlineAnswerMoreKindsTests.rates
                    }
                }
                r.start()
                r.host.type("300 USD")
                #expect(r.host.settle(timeout: 10) { r.host.ghost == " (≈ ¥2,100)" }, "\(hours)")
            }
        }
        #expect(asked.withLock { $0 } == 0)
        try FileManager.default.removeItem(at: file.deletingLastPathComponent())
    }

    static func waitingForRates(_ rates: CurrencyRates = InlineAnswerMoreKindsTests.rates) -> (rig: InlineAnswerSessionTests.Rig, arrive: () -> Void) {
        let (opened, gate) = AsyncStream.makeStream(of: Void.self)
        let r = InlineAnswerMoreKindsTests.rig {
            $0.currencyRates = CurrencyRatesStore(file: nil) {
                for await _ in opened { break }
                return rates
            }
        }
        r.start()
        return (r, { gate.yield() })
    }

    @Test func theAnswerTakesThePlaceOfWhatTheAISuggestedMeanwhile() async {
        await withInterfaceLanguage("en") {
            let (r, arrive) = Self.waitingForRates()
            r.host.type("300 USD")
            r.pauseEnds()
            #expect(r.host.ghost == " and more.")
            arrive()
            #expect(r.host.settle(timeout: 10) { r.host.ghost == " (≈ ¥2,100)" }, "\(r.host.ghost ?? "nothing")")
            r.take()
            #expect(r.host.document == "300 USD (≈ ¥2,100)" && r.model.requests.count == 1)
        }
    }

    @Test(arguments: [true, false]) func anOldTablesAnswerIsWorkedOutAgainWithTheNewOne(stillThere: Bool) async throws {
        let file = TestScratch.temporary("rates-\(UUID().uuidString)/rates.json"), now = Platform.current.clock.now
        let old = CurrencyRates(perDollar: ["USD": 1, "CNY": 8], fetchedAt: now.addingTimeInterval(-48 * 3600))
        try FileManager.default.createDirectory(at: file.deletingLastPathComponent(), withIntermediateDirectories: true)
        try JSONEncoder().encode(old).write(to: file)
        let fails = Locked(initialState: true), (opened, gate) = AsyncStream.makeStream(of: Void.self)
        let time = Locked(initialState: now)
        let store = CurrencyRatesStore(file: file, now: { time.withLock { $0 } }, download: {
            if fails.withLock({ $0 }) { throw URLError(.timedOut) }
            for await _ in opened { break }
            return stillThere ? InlineAnswerMoreKindsTests.rates : CurrencyRates(perDollar: ["USD": 1, "EUR": 0.9], fetchedAt: now)
        })
        try await CurrencyRatesStoreTests.arrives(store)
        fails.withLock { $0 = false }
        time.withLock { $0 += 2 * 3600 }
        await withInterfaceLanguage("en") {
            let r = InlineAnswerMoreKindsTests.rig { $0.currencyRates = store }
            r.start()
            r.host.type("300 USD")
            #expect(r.host.ghost == " (≈ ¥2,400)")
            gate.yield()
            let now = stillThere ? " (≈ ¥2,100)" : nil
            #expect(r.host.settle(timeout: 10) { r.host.ghost == now }, "\(r.host.ghost ?? "nothing")")
            r.clock.advance(0.2)
            #expect(r.host.press(InlineAnswerSessionTests.tab) == stillThere)
            #expect(r.host.document == "300 USD" + (now ?? ""))
        }
        try FileManager.default.removeItem(at: file.deletingLastPathComponent())
    }

    @Test func aDownloadThatEndsWhileTheKeyIsHandledIsAnsweredToo() async throws {
        let store = CurrencyRatesStore(file: nil) { InlineAnswerMoreKindsTests.rates }
        try await CurrencyRatesStoreTests.arrives(store)
        await withInterfaceLanguage("en") {
            let r = InlineAnswerMoreKindsTests.rig { $0.currencyRates = CurrencyRatesStore(file: nil) { throw URLError(.timedOut) } }
            r.start()
            r.host.type("300 USD")
            #expect(r.host.ghost == nil)
            r.host.session.services.currencyRates = store
            r.host.session.inlineAnswerLooksUp(after: "D", seen: nil)
            #expect(r.host.settle(timeout: 10) { r.host.ghost == " (≈ ¥2,100)" })
        }
    }

    @Test(arguments: [(" to TWD", 9), (" to Euro", 9), (" To yen", 9), (" to nobody", 10), (" ", 9), (" and", 10), (" in ", 10), ("换成台币", 9), ("的", 10)])
    func namingATargetIsNotTurningTheAnswerDown(_ goesOn: String, notTaken: Int) async throws {
        let store = CurrencyRatesStore(file: nil) { InlineAnswerMoreKindsTests.rates }
        try await CurrencyRatesStoreTests.arrives(store)
        try await withInterfaceLanguage("en") {
            let r = InlineAnswerMoreKindsTests.rig { $0.currencyRates = store }
            r.start()
            let app = try #require(r.host.session.app)
            r.store.learn { $0.setAnswersNotTaken(9, .currency, in: app) }
            r.host.type("300 USD")
            #expect(r.host.ghost == " (≈ ¥2,100)")
            r.host.type(goesOn)
            #expect((r.host.ghost != nil) == (notTaken == 9), "\(r.host.ghost ?? "nothing")")
            if notTaken == 10 { r.start() }
            #expect(r.store.learning.answersNotTaken(.currency, in: app) == notTaken)
        }
    }

    @Test(arguments: [("\t", 0), ("x", 5), ("", 4)])
    func aConversionThatComesBackAfterALateSpaceCountsOnce(_ then: String, notTaken: Int) async throws {
        let store = CurrencyRatesStore(file: nil) { InlineAnswerMoreKindsTests.rates }
        try await CurrencyRatesStoreTests.arrives(store)
        try await withInterfaceLanguage("en") {
            let r = InlineAnswerMoreKindsTests.rig { $0.currencyRates = store }
            r.start()
            let app = try #require(r.host.session.app)
            r.store.learn { $0.setAnswersNotTaken(4, .currency, in: app) }
            r.host.type("300 USD")
            #expect(r.host.ghost == " (≈ ¥2,100)")
            var context = r.host.context(wantedFor: FakeHost.space)
            context.text = nil
            r.host.session.autocomplete.known = nil
            r.host.press(FakeHost.space, with: context)
            r.pauseEnds()
            #expect(r.host.ghost == "(≈ ¥2,100)", "\(r.host.ghost ?? "nothing")")
            if then == "\t" { r.take() } else { r.host.type(then) }
            r.start()
            #expect(r.store.learning.answersNotTaken(.currency, in: app) == notTaken)
        }
    }

    @Test(arguments: [("300 US", "D"), ("300美", "元"), ("300 E", "uro"), ("300 Eur", "o"), ("300 USD to JP", "Y"), ("300 US", "D to TWD"), ("300 US", "D  to TWD"), ("300 ", "USD to TWD"), ("300美", "元换成台币"), ("300 y", "en in euros"), ("3", "00 USD"), ("3", "00美元"), ("3", " 万美元"), ("1.", "5 USD"), ("I owe ", "300 USD")], [true, false])
    func anAmountThatWasPartlyThereAlreadyGetsItsRates(_ amount: (there: String, typed: String), usedUp: Bool) async {
        await withInterfaceLanguage("en") {
            let r = InlineAnswerSessionTests().rig(
                wantedOnly: true, services: { $0.currencyRates = CurrencyRatesStore(file: nil) { InlineAnswerMoreKindsTests.rates } })
            r.start(amount.there)
            if usedUp { r.store.cloudFailed(ProviderError.quotaExhausted, uptime: r.clock.now) }
            r.host.type(amount.typed)
            r.pauseEnds()
            #expect(r.host.settle(timeout: 10) { r.host.ghost?.contains { "≈约".contains($0) } == true }, "\(r.host.ghost ?? "nothing")")
            #expect(!usedUp || r.model.requests.isEmpty)
        }
    }

    enum Caret: CaseIterable { case stays, moves, movesByAClick }

    @Test(arguments: Caret.allCases) func ratesThatArriveOnceTheCaretIsElsewhereShowNothing(caret: Caret) async {
        await withInterfaceLanguage("en") {
            let (r, arrive) = Self.waitingForRates(), clickedAt = Locked<TimeInterval?>(initialState: nil), clock = r.clock
            r.host.session.services.buttonUsedWithin = { seconds in clickedAt.withLock { $0 }.map { clock.now - $0 <= seconds } ?? false }
            r.host.document = "500 EUR\n"
            r.host.caretOffset = 8
            r.host.type("300 USD")
            clock.advance(1)
            if caret == .movesByAClick { clickedAt.withLock { $0 = clock.now } }
            if caret != .stays { r.host.caretOffset = 7 }
            clock.advance(1)
            arrive()
            #expect(r.host.settle(timeout: caret == .stays ? 10 : 0.5) { r.host.ghost != nil } == (caret == .stays), "\(r.host.ghost ?? "nothing")")
            for _ in 0..<4 where caret == .moves { r.pauseEnds() }
            #expect(caret != .moves || r.host.ghost?.contains("≈") != true, "\(r.host.ghost ?? "nothing")")
        }
    }

    @Test func onlyWhatMayEndACurrencyIsReadForWithoutTheAI() {
        for typed in ["D", "D ", "D t", "D to TW", "USD to TWD", "元", "元换", "uro in y"] { #expect(InlineAnswer.mayEndACurrency(typed), "\(typed)") }
        for typed in ["", " ", "at", "Dt", "Hello", "D and", "s are", "元的", "to TWD"] { #expect(!InlineAnswer.mayEndACurrency(typed), "\(typed)") }
    }

    @Test(arguments: [true, false]) func aClickIntoAnAmountDownloadsNothing(clicks: Bool) async {
        await withInterfaceLanguage("en") {
            let asked = Locked(initialState: 0), clickedAt = Locked<TimeInterval?>(initialState: nil)
            let r = InlineAnswerSessionTests().rig(
                wantedOnly: true,
                services: {
                    $0.currencyRates = CurrencyRatesStore(file: nil) {
                        asked.withLock { $0 += 1 }
                        return InlineAnswerMoreKindsTests.rates
                    }
                })
            let clock = r.clock
            r.host.session.services.buttonUsedWithin = { seconds in clickedAt.withLock { $0 }.map { clock.now - $0 <= seconds } ?? false }
            r.start("300 US")
            r.host.type("D")
            clock.advance(0.1)
            if clicks { clickedAt.withLock { $0 = clock.now } }
            r.pauseEnds()
            #expect(r.host.settle(timeout: clicks ? 0.5 : 10) { asked.withLock { $0 } > 0 } == !clicks)
        }
    }

    @Test(arguments: [("300 USD to", " TWD"), ("300 USD ", "to TWD"), ("300 ", "USD to TWD"), ("", "300 USD to TWD")], [1, 4])
    func ratesNotHereYetAreAskedForOnceALateFieldCatchesUp(_ text: (there: String, typed: String), late: Int) async {
        await withInterfaceLanguage("en") {
            let r = InlineAnswerSessionTests().rig(
                wantedOnly: true, services: { $0.currencyRates = CurrencyRatesStore(file: nil) { InlineAnswerMoreKindsTests.rates } })
            r.start(text.there)
            let pauses = Locked(initialState: 0)
            r.host.reading = FakeHost.FieldReads(
                context: { [unowned host = r.host] in
                    var context = host.context
                    if pauses.withLock({ $0 }) < 2 { context.text = FieldText(before: String(host.document.dropLast(late)), after: "") }
                    return context
                }, text: { _ in nil })
            for character in text.typed {
                let key = character == " " ? FakeHost.space : KeyEvent(keyCode: 0, characters: String(character))
                var context = r.host.context(wantedFor: key)
                context.text = nil
                r.host.press(key, with: context)
            }
            for _ in 0..<4 where r.host.ghost?.contains("≈") != true {
                pauses.withLock { $0 += 1 }
                r.pauseEnds()
                r.host.settle(timeout: 1) { r.host.ghost?.contains("≈") == true }
            }
            #expect(r.host.ghost == " (≈ NT$9,600)", "\(r.host.ghost ?? "nothing")")
        }
    }

    enum Rates: CaseIterable { case there, onTheWay, slow }

    @Test(arguments: Rates.allCases, [(false, false), (false, true), (true, false), (true, true)])
    func theAnswerTakesThePlaceOfASuggestionThatIsTypedThrough(rates: Rates, told: (afterAWhile: Bool, late: Bool)) async throws {
        let (opened, gate) = AsyncStream.makeStream(of: Void.self)
        let store = CurrencyRatesStore(file: nil) {
            for await _ in opened where rates == .slow { break }
            return InlineAnswerMoreKindsTests.rates
        }
        if rates != .slow { gate.finish() }
        if rates == .there { try await CurrencyRatesStoreTests.arrives(store) }
        await withInterfaceLanguage("en") {
            let r = InlineAnswerSessionTests().rig(wantedOnly: true, suggests: " TWD exchange rate", services: { $0.currencyRates = store })
            r.start()
            r.host.type("300 USD to")
            r.pauseEnds()
            #expect(r.host.ghost == " TWD exchange rate")
            if told.afterAWhile { r.clock.advance(4) }
            for character in " TWD" {
                let key = character == " " ? FakeHost.space : KeyEvent(keyCode: 0, characters: String(character))
                var context = r.host.context(wantedFor: key)
                if told.late, let text = context.text {
                    context.text = FieldText(before: String(text.before.dropLast()), after: text.after)
                }
                r.host.press(key, with: context)
            }
            if r.host.ghost != " (≈ NT$9,600)" { r.pauseEnds() }
            gate.yield()
            #expect(r.host.settle(timeout: 10) { r.host.ghost == " (≈ NT$9,600)" }, "\(r.host.ghost ?? "nothing")")
        }
    }

    @Test(arguments: [("300 USD ", "to", " TWD", " exchange rate", " (≈ NT$9,600)"), ("15% ", "of", " 230", " people", " = 34.5"), ("my ", "email", " is", " here", " li@example.com")])
    func theAnswerOfATextThatWasPartlyThereTakesThePlaceOfASuggestionTypedThrough(
        _ text: (there: String, typed: String, through: String, rest: String, answer: String)
    ) async throws {
        let store = CurrencyRatesStore(file: nil) { InlineAnswerMoreKindsTests.rates }
        try await CurrencyRatesStoreTests.arrives(store)
        await withInterfaceLanguage("en") {
            let r = InlineAnswerSessionTests().rig(wantedOnly: true, suggests: text.through + text.rest, services: {
                $0.currencyRates = store
                $0.accountMail = { "li@example.com" }
            })
            r.start(text.there)
            r.host.type(text.typed)
            r.pauseEnds()
            #expect(r.host.ghost == text.through + text.rest)
            r.clock.advance(4)
            for character in text.through {
                let key = character == " " ? FakeHost.space : KeyEvent(keyCode: 0, characters: String(character))
                var context = r.host.context(wantedFor: key)
                context.text = nil
                r.host.press(key, with: context)
            }
            #expect(r.host.ghost == text.rest)
            r.pauseEnds()
            #expect(r.host.settle(timeout: 10) { r.host.ghost == text.answer }, "\(r.host.ghost ?? "nothing")")
        }
    }

    @Test func aSuggestionTypedThroughStaysWhenNoRatesCanCome() async {
        struct Offline: Error {}
        let store = CurrencyRatesStore(file: nil) { throw Offline() }
        await withInterfaceLanguage("en") {
            let r = InlineAnswerSessionTests().rig(wantedOnly: true, suggests: " TWD exchange rate", services: { $0.currencyRates = store })
            r.start()
            r.host.type("300 USD to")
            r.pauseEnds()
            r.clock.advance(4)
            r.host.type(" TWD")
            r.pauseEnds()
            #expect(!r.host.settle(timeout: 1) { r.host.ghost != " exchange rate" } && r.model.requests.count == 1)
        }
    }

    @Test func theAnswerStaysWhenTheAIAnswersAfterIt() async {
        await withInterfaceLanguage("en") {
            let (r, arrive) = Self.waitingForRates()
            r.model.hold = true
            r.host.type("300 USD")
            r.clock.advance(1)
            r.host.fireTimers { if case .autocomplete = $0 { true } else { false } }
            #expect(r.host.settle(timeout: 10) { r.model.isWaiting() })
            arrive()
            #expect(r.host.settle(timeout: 10) { r.host.ghost == " (≈ ¥2,100)" })
            r.model.release(" and more.")
            #expect(r.host.settle(timeout: 10) { r.host.session.autocomplete.asked == nil })
            #expect(r.host.ghost == " (≈ ¥2,100)")
        }
    }

    @Test(arguments: [true, false]) func ratesWithoutTheCurrencyDoNotAskTheAIAgain(pauseFirst: Bool) async {
        await withInterfaceLanguage("en") {
            let (r, arrive) = Self.waitingForRates(CurrencyRates(perDollar: ["USD": 1, "CNY": 7], fetchedAt: Platform.current.clock.now))
            r.host.type("300 GBP")
            if pauseFirst { r.pauseEnds() }
            let reads = r.host.fieldReads
            arrive()
            #expect(r.host.settle(timeout: 10) { r.host.fieldReads > reads })
            if !pauseFirst {
                #expect(r.model.requests.isEmpty && r.host.ghost == nil)
                r.pauseEnds()
            }
            #expect(r.model.requests.count == 1 && r.host.ghost == " and more.")
        }
    }

    @Test func nothingWaitsForASignInThatIsNotLookedUp() async {
        await withInterfaceLanguage("en") {
            let r = InlineAnswerSessionTests().rig(change: { $0.cloudAutocompleteMac = nil }) {
                $0.currencyRates = CurrencyRatesStore(file: nil) { InlineAnswerMoreKindsTests.rates }
            }
            r.start()
            r.host.type("300 USD")
            #expect(r.host.session.autocomplete.answersWaitForRoute == nil)
            let pending = InlineAnswerMoreKindsTests.rig { $0.currencyRates = CurrencyRatesStore(file: nil) { InlineAnswerMoreKindsTests.rates } }
            pending.start()
            pending.host.session.autocomplete.fastRoute = nil
            pending.host.type("300 USD")
            #expect(pending.host.session.autocomplete.answersWaitForRoute != nil)
            pending.host.send(.blur)
            #expect(pending.host.session.autocomplete.answersWaitForRoute == nil)
        }
    }

    @Test(arguments: [true, false]) func anAmountTypedBeforeTheSignInIsKnownGetsItsRates(signedIn: Bool) async {
        await withInterfaceLanguage("en") {
            let asked = Locked(initialState: 0)
            let r = InlineAnswerMoreKindsTests.rig {
                $0.currencyRates = CurrencyRatesStore(file: nil) {
                    asked.withLock { $0 += 1 }
                    return InlineAnswerMoreKindsTests.rates
                }
            }
            r.start()
            r.host.session.autocomplete.fastRoute = nil
            r.host.type("300 USD")
            #expect(!r.host.settle(timeout: 0.3) { asked.withLock { $0 } > 0 })
            InlineAnswerMoreKindsTests.update(.routed(signedIn ? .cloud(.hosted) : nil, lookup: r.host.session.autocomplete.routeLookup), to: r.host)
            let shows = r.host.settle(timeout: signedIn ? 10 : 0.3) { r.host.ghost == " (≈ ¥2,100)" }
            #expect(shows == signedIn && asked.withLock { $0 } == (signedIn ? 1 : 0))
        }
    }

    @Test func nothingIsDownloadedWhileTheSwitchShowsOff() async {
        await withInterfaceLanguage("en") {
            let asked = Locked(initialState: 0)
            func store() -> CurrencyRatesStore {
                CurrencyRatesStore(file: nil) {
                    asked.withLock { $0 += 1 }
                    return InlineAnswerMoreKindsTests.rates
                }
            }
            let elsewhere = InlineAnswerSessionTests().rig(change: { $0.cloudAutocompleteMac = nil }) { $0.currencyRates = store() }
            elsewhere.start()
            elsewhere.host.type("300 USD")
            #expect(!elsewhere.host.settle(timeout: 0.5) { asked.withLock { $0 } > 0 } && elsewhere.host.ghost == nil)
            let signedOut = InlineAnswerMoreKindsTests.rig { $0.currencyRates = store() }
            signedOut.start()
            signedOut.store.cloudFailed(ProviderError.signedOut, uptime: signedOut.clock.now)
            signedOut.host.type("300 USD")
            #expect(!signedOut.host.settle(timeout: 0.5) { asked.withLock { $0 } > 0 } && signedOut.host.ghost == nil)
        }
    }
}

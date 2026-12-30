import Foundation
import Testing
@testable import AllInOneIMECore
import AllInOneIMETestSupport

@Suite(.serialized)
struct InlineAnswer082CurrencyRatesAcceptanceTests {
    typealias Session = InlineAnswer082Session

    final class Bank: Sendable {
        private let state = Locked(initialState: (now: Date(), downloads: 0))
        var now: Date { state.withLock { $0.now } }
        var downloads: Int { state.withLock { $0.downloads } }
        func advance(hours: Double) { state.withLock { $0.now += hours * 3600 } }

        func download() -> CurrencyRates {
            state.withLock {
                $0.downloads += 1
                return InlineAnswer082.rates(fetchedAt: $0.now)
            }
        }

        func store() -> CurrencyRatesStore {
            CurrencyRatesStore(file: nil, now: { self.now }, download: { self.download() })
        }
    }

    static func rig(_ bank: Bank, _ store: CurrencyRatesStore, region: String = "CN") -> Session.Rig {
        Session.rig(region: region) { $0.currencyRates = store }
    }

    static func typeAnew(_ r: Session.Rig, _ typed: String) {
        r.host.document = ""
        r.host.focus()
        r.host.type(typed)
    }

    static func ratesCome(_ r: Session.Rig, _ bank: Bank, _ store: CurrencyRatesStore) {
        typeAnew(r, "机票 300 USD")
        #expect(r.host.settle(timeout: 10) { store.current(now: bank.now) != nil })
    }

    @Test func nothingIsDownloadedUntilAnAmountWithACurrencyIsTyped() async {
        await withInterfaceLanguage("en") {
            let bank = Bank(), store = bank.store(), r = Self.rig(bank, store)
            for typed in ["Hello there", "I have 300", "3+5=", "5 miles", "100 pounds", "$100", "100元", "USD"] { Self.typeAnew(r, typed) }
            r.host.settle(timeout: 0.3) { bank.downloads > 0 }
            #expect(bank.downloads == 0 && store.current(now: bank.now) == nil)
            Self.ratesCome(r, bank, store)
            #expect(bank.downloads == 1)
        }
    }

    @Test(arguments: [("机票 300 USD", "（约 2012 元）"), ("It was 300 USD to TWD", " (≈ NT$9,588)")])
    func withTheRatesTabAddsItAndShiftTabIsTheApps(_ typed: String, _ ghost: String) async {
        await withInterfaceLanguage("en") {
            let bank = Bank(), store = bank.store(), r = Self.rig(bank, store)
            Self.ratesCome(r, bank, store)
            Session.shows(r, typed, ghost)
            Session.takes(r, leaving: typed + ghost)
            Session.shows(r, typed, ghost)
            Session.leavesToTheApp(r, Session.shiftTab)
        }
    }

    @discardableResult
    static func pausesUntil(_ r: Session.Rig, within seconds: TimeInterval = 10, _ done: () -> Bool) -> Bool {
        r.host.settle(timeout: seconds) {
            r.host.fireTimers { if case .autocomplete = $0 { true } else { false } }
            return done()
        }
    }

    enum Off: String, CaseIterable, Sendable {
        case signedOut, turnedOnOnAnotherMac, notTurnedOnHere

        var signedIn: Bool { self != .signedOut }

        func rig(_ store: CurrencyRatesStore, _ model: CloudModel) -> Session.Rig {
            let settings = Session.Settings()
            switch self {
            case .signedOut: break
            case .turnedOnOnAnotherMac: settings.config.cloudAutocompleteMac = CloudAutocomplete.otherMac
            case .notTurnedOnHere: settings.config.cloudAutocompleteMac = nil
            }
            #expect(!Autocomplete.switchState(settings.config, signedIn: signedIn).on, "the premise: the switch shows off")
            return Session.rig(settings) {
                $0.converter = model.converter(signedIn: signedIn) { settings.config }
                $0.currencyRates = store
            }
        }
    }

    @Test(arguments: Off.allCases)
    func whileTheSwitchShowsOffNothingIsDownloadedAndNothingShows(_ off: Off) async {
        await withInterfaceLanguage("en") {
            let bank = Bank(), store = bank.store(), model = CloudModel(), r = off.rig(store, model)
            for typed in ["机票 300 USD", "300 USD to TWD"] {
                Self.typeAnew(r, typed)
                #expect(!Self.pausesUntil(r, within: 0.5) { bank.downloads > 0 || r.host.ghost != nil }, "\(off), \(typed)")
            }
            #expect(bank.downloads == 0 && store.current(now: bank.now) == nil)
            #expect(model.requests.isEmpty && r.host.noticeAlone == nil)
            Session.shows(r, "3+5=", "8")
        }
    }

    @Test(arguments: Off.allCases)
    func whileTheSwitchShowsOffATableStillCurrentIsUsedButNotRenewed(_ off: Off) async {
        await withInterfaceLanguage("en") {
            let bank = Bank(), store = bank.store(), model = CloudModel()
            Self.ratesCome(Self.rig(bank, store), bank, store)
            bank.advance(hours: 48)
            let r = off.rig(store, model)
            Session.shows(r, "机票 300 USD", "（约 2012 元）")
            #expect(!Self.pausesUntil(r, within: 0.5) { bank.downloads > 1 }, "\(off)")
            #expect(model.requests.isEmpty)
        }
    }

    @Test func withTheDaysQuotaUsedUpTheAnswerStillComesUpByItself() async {
        await withInterfaceLanguage("en") {
            let bank = Bank(), store = bank.store(), settings = Session.Settings(), stub = StubHTTP()
            stub.register(host: CloudAutocomplete.host, CloudAutocompleteLimitsAcceptanceTests.usedUp)
            let r = Session.rig(settings) {
                $0.converter = CloudAutocomplete.converter(stub, key: CloudAutocomplete.session, model: ContinuingModel()) { settings.config }
                $0.currencyRates = store
            }
            Self.typeAnew(r, "Hello wor")
            r.pauseEnds()
            let state = Autocomplete.switchState(settings.config, signedIn: true, cloud: r.store.cloudState())
            #expect(state == .init(on: true, available: true, reason: .usedUp) && r.host.ghost == nil, "the premise: used up, still on")
            Self.typeAnew(r, "机票 300 USD")
            #expect(Self.pausesUntil(r) { r.host.ghost != nil })
            #expect(r.host.ghost == "（约 2012 元）", "no key since the amount")
            #expect(bank.downloads == 1 && stub.allRequests.count == 1 && r.host.noticeAlone == nil)
            r.clock.advance(0.5)
            Session.takes(r, leaving: "机票 300 USD（约 2012 元）")
        }
    }

    static func heldRig(_ bank: Bank) -> (rig: Session.Rig, store: CurrencyRatesStore, letGo: () -> Void) {
        let (held, gate) = AsyncStream<Void>.makeStream(), settings = Session.Settings(), model = CloudModel()
        let store = CurrencyRatesStore(file: nil, now: { bank.now }, download: {
            let rates = bank.download()
            for await _ in held {}
            return rates
        })
        let rig = Session.rig(settings) {
            $0.converter = model.converter { settings.config }
            $0.currencyRates = store
        }
        return (rig, store, { gate.finish() })
    }

    @Test func whatIsTypedOnDuringTheDownloadIsAnsweredWhenItArrives() async {
        await withInterfaceLanguage("en") {
            let bank = Bank(), (r, _, letGo) = Self.heldRig(bank)
            Self.typeAnew(r, "300 USD")
            #expect(r.host.settle(timeout: 10) { bank.downloads == 1 })
            r.host.type(" to TWD")
            #expect(r.host.ghost == nil && r.host.document == "300 USD to TWD", "the table isn't there yet")
            letGo()
            #expect(Self.pausesUntil(r) { r.host.ghost != nil })
            #expect(r.host.ghost == " (≈ NT$9,588)", "no key since")
            #expect(bank.downloads == 1)
            r.clock.advance(0.5)
            Session.takes(r, leaving: "300 USD to TWD (≈ NT$9,588)")
        }
    }

    @Test func typedOnIntoOtherWordsNothingShowsWhenItArrives() async {
        await withInterfaceLanguage("en") {
            let bank = Bank(), (r, store, letGo) = Self.heldRig(bank)
            Self.typeAnew(r, "300 USD")
            #expect(r.host.settle(timeout: 10) { bank.downloads == 1 })
            r.host.type(" for the flight")
            letGo()
            #expect(r.host.settle(timeout: 10) { store.current(now: bank.now) != nil })
            #expect(!Self.pausesUntil(r, within: 0.5) { r.host.ghost != nil }, "\(r.host.ghost ?? "")")
            #expect(bank.downloads == 1)
        }
    }

    @Test func onceADayAtMost() async {
        await withInterfaceLanguage("en") {
            let bank = Bank(), store = bank.store(), r = Self.rig(bank, store)
            Self.ratesCome(r, bank, store)
            for _ in 1...3 { Self.typeAnew(r, "500 EUR") }
            bank.advance(hours: 23)
            Self.typeAnew(r, "20 GBP")
            r.host.settle(timeout: 0.3) { bank.downloads > 1 }
            #expect(bank.downloads == 1)
            bank.advance(hours: 2)
            Self.typeAnew(r, "20 GBP")
            #expect(r.host.settle(timeout: 10) { bank.downloads == 2 })
        }
    }

    @Test func aDownloadThatFailsLeavesNoAnswer() async {
        await withInterfaceLanguage("en") {
            let tried = Locked(initialState: 0)
            let store = CurrencyRatesStore(file: nil, now: { Date() }, download: {
                tried.withLock { $0 += 1 }
                throw URLError(.notConnectedToInternet)
            })
            let r = Session.rig { $0.currencyRates = store }
            Self.typeAnew(r, "300 USD")
            #expect(r.host.settle(timeout: 10) { tried.withLock { $0 } >= 1 })
            Self.typeAnew(r, "300 USD")
            #expect(r.host.ghost == nil && r.host.noticeAlone == nil && store.current(now: Date()) == nil)
        }
    }

    @Test func aTableOlderThanSevenDaysIsNotCurrent() async {
        await withInterfaceLanguage("en") {
            let bank = Bank(), store = bank.store(), r = Self.rig(bank, store)
            Self.ratesCome(r, bank, store)
            #expect(store.current(now: bank.now + 6.99 * 86400) != nil)
            #expect(store.current(now: bank.now + 7.01 * 86400) == nil)
        }
    }
}

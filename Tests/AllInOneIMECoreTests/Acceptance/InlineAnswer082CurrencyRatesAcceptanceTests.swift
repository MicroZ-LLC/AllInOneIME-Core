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

    @Test func withTheRatesTabAddsAndShiftTabPutsItInItsPlace() async {
        await withInterfaceLanguage("en") {
            for (key, document) in [(FakeHost.tab, "机票 300 USD（约 2012 元）"), (Session.shiftTab, "机票 约 2012 元")] {
                let bank = Bank(), store = bank.store(), r = Self.rig(bank, store)
                Self.ratesCome(r, bank, store)
                Session.shows(r, "机票 300 USD", "（约 2012 元）")
                Session.takes(r, key, leaving: document)
            }
        }
    }

    @Test func shiftTabTakesTheNamedTargetWithIt() async {
        await withInterfaceLanguage("en") {
            let bank = Bank(), store = bank.store(), r = Self.rig(bank, store)
            Self.ratesCome(r, bank, store)
            Session.shows(r, "It was 300 USD to TWD", " (≈ NT$9,588)")
            Session.takes(r, Session.shiftTab, leaving: "It was ≈ NT$9,588")
        }
    }

    @Test func signedOutTheAnswerComesUpByItselfOnceTheRatesHaveArrived() async {
        await withInterfaceLanguage("en") {
            let bank = Bank(), store = bank.store(), settings = Session.Settings(), model = CloudModel()
            let r = Session.rig(settings) {
                $0.converter = model.converter(signedIn: false) { settings.config }
                $0.currencyRates = store
            }
            Self.typeAnew(r, "机票 300 USD")
            r.host.settle(timeout: 10) {
                r.host.fireTimers { if case .autocomplete = $0 { true } else { false } }
                return r.host.ghost != nil
            }
            #expect(r.host.ghost == "（约 2012 元）", "no key since the amount")
            #expect(bank.downloads == 1 && model.requests.isEmpty && r.host.noticeAlone == nil)
            r.clock.advance(0.5)
            Session.takes(r, FakeHost.tab, leaving: "机票 300 USD（约 2012 元）")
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

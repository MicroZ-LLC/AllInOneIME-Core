import Foundation
import Testing
@testable import AllInOneIMECore
import AllInOneIMETestSupport

@Suite(.serialized) struct InlineAnswerMoreKindsTests {
    static let rates = CurrencyRates(
        perDollar: ["USD": 1, "EUR": 0.9, "JPY": 150, "CNY": 7, "TWD": 32, "SEK": 9, "KWD": 0.3], fetchedAt: Platform.current.clock.now)

    static func text(_ before: String, region: String = "CN", language: String = "zh-Hans") -> String? {
        var setting = InlineAnswerTests.setting(region: region, language: language, now: "2026-12-29T04:00:00Z")
        setting.rates = CurrencyRates(perDollar: rates.perDollar, fetchedAt: setting.now)
        (setting.mail, setting.link) = ("li@example.com", "https://example.com/a")
        return InlineAnswer.answer(before: before, after: "", in: setting)?.text
    }

    @Test(arguments: [
        ("3 万美元", "（约 21 万元）"), ("三万美元", "（约 21 万元）"), ("十五万美元", "（约 105 万元）"), ("两三万美元", nil), ("几万美元", nil), ("1亿美元", "（约 7 亿元）"),
        ("999999999999亿美元", nil),
        ("100 SEK", "（约 77.78 元）"), ("100 usd to SEK", "（约 900 SEK）"), ("100 USD to USD", nil), ("0 USD", nil),
    ])
    func moreAmounts(_ typed: String, _ answer: String?) { #expect(Self.text(typed) == answer) }

    @Test(arguments: [
        "周三美元", "下周一欧元", "统一日元", "唯一欧元", "上百美元", "200到300美元", "200~300 USD", "1 300 USD", "负300美元", "每周三打八折", "周五打八折", "双十一打八折",
        "双11打八折", "满300打八折", "买2打8折", "唯一的 15%", "其中之一的15%", "周三 三个人分", "480两三个人分", "3 days until Christmas", "A few days until Christmas",
        "two days until Halloween", "三点一二五元，大写：", "差一点到三点", "问题就出在这里：", "没有链接：", "这不是我的邮箱：", "1 300元，大写：", "12 300元，大写：", "100到200元，大写：",
        "1 300 打八折", "1 300 的 15%", "2 300 split 3 ways", "满 300 打八折", "买 2 打 8 折", "消费300元打八折", "十一打八折", "618打八折", "200 to 300 EUR",
        "between 200 and 300 EUR", "200或300美元", "每一美元", "There aren't many days until Christmas", "3+ days until Christmas",
        "(3) days until Christmas", "问题在这里：", "Not sure if my email is", "What my email is", "-¥3200元，大写：", "−￥3200，大写：", "－¥3200元，大写：", "－3200元，大写：", "-¥ 3200元，大写：", "- 3200 元，大写：", "- ¥ 3200 元，大写：", "1 050% of 200", "1 050%的200", "10 - 15% of 200", "10到15%的200", "负 3200元，大写：", "负 ¥3200元，大写：", "負 300美元", "负¥3200元，大写：", "¥-3200元，大写：", "100到¥200元，大写：",
    ])
    func wordsThatOnlyLookLikeIt(_ typed: String) { #expect(Self.text(typed) == nil) }

    @Test(arguments: [
        ("每周300美元", "（约 2100 元）"), ("合同300美元", "（约 2100 元）"), ("涨到300美元", "（约 2100 元）"), ("再加上一百美元", "（约 700 元）"), ("480三个人分", "，每人 160"),
        ("480十二个人分", "，每人 40"), ("480 100个人分", "，每人 4.8"), ("15% of 230.5", " = 34.58"), ("我的 email 是", "li@example.com"),
        ("How many days until Christmas", " = 361"),
        ("How many more days until Christmas", " = 361"), ("Number of days until Christmas", " = 361"), ("周三 300美元", "（约 2100 元）"),
        ("12/29 300美元", "（约 2100 元）"), ("12:30 300美元", "（约 2100 元）"), ("PS5 500美元", "（约 3500 元）"), ("加上十美元", "（约 70 元）"),
        ("每单三美元", "（约 21 元）"), ("同期三美元", "（约 21 元）"), ("输出链接：", "https://example.com/a"), ("学费3000打八折", " = 2400"), ("- 300美元", "（约 2100 元）"), ("一双 300美元", "（约 2100 元）"), ("合计¥3200元，大写：", "叁仟贰佰元整"), ("合计 ￥ 3200，大写：", "叁仟贰佰元整"),
    ])
    func wordsAroundIt(_ typed: String, _ answer: String) { #expect(Self.text(typed) == answer) }

    @Test func spacesBeforeTheWordsStay() async {
        await withInterfaceLanguage("en") {
            let r = Self.rig { $0.accountMail = { "li@example.com" } }
            r.start("  我的邮")
            r.host.type("箱")
            #expect(r.host.ghost == "：li@example.com")
            r.take()
            #expect(r.host.document == "  我的邮箱：li@example.com")
        }
    }

    @Test func theClipboardsHistoryIsReadOnlyAfterItsWords() async {
        await withInterfaceLanguage("en") {
            let reads = Locked(initialState: 0)
            let r = Self.rig {
                $0.clipboardHistory = ClipboardHistoryServices(
                    state: { .recording },
                    items: {
                        reads.withLock { $0 += 1 }
                        return [ClipboardHistoryItem(text: "https://example.com/a", copiedAt: Platform.current.clock.now)]
                    })
            }
            for typed in ["他是", "Note:", "我们说：", "3+5=", "https:"] {
                r.start()
                r.host.type(typed)
            }
            #expect(reads.withLock { $0 } == 0)
            r.start()
            r.host.type("链接：")
            #expect(r.host.ghost == "https://example.com/a" && reads.withLock { $0 } > 0)
        }
    }

    @Test func aTraditionalAmountNamesTheYuan() {
        #expect(Self.text("300美元", language: "zh-Hant") == "（約 2100 人民幣）")
        #expect(Self.text("3萬美元", region: "TW", language: "zh-Hant") == "（約 96 萬新台幣）")
    }

    @Test(arguments: [("下午3点到2点", "（11 小时）"), ("晚上10点到6点", "（8 小时）"), ("上午9点到9点", nil), ("12:00 到 0:00", "（12 小时）")])
    func moreTimes(_ typed: String, _ answer: String?) { #expect(Self.text(typed) == answer) }

    @Test func aDayThatIsOnlyInALeapYear() {
        #expect(Self.text("离2月29日还有") != nil)
        #expect(Self.text("离4月31日还有") == nil)
    }

    static func rig(_ adjust: @escaping (inout SessionServices) -> Void) -> InlineAnswerSessionTests.Rig {
        InlineAnswerSessionTests().rig(services: adjust)
    }

    @Test(arguments: [true, false]) func theAnswerComesUpWhenTheRatesArrive(usedUp: Bool) async {
        await withInterfaceLanguage("en") {
            let r = Self.rig {
                $0.inlineAnswerPlace = { .init(timeZone: .gmt, region: "CN") }
                $0.currencyRates = CurrencyRatesStore(file: nil) { Self.rates }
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
            let r = Self.rig {
                $0.currencyRates = CurrencyRatesStore(file: nil) {
                    for await _ in opened { break }
                    return Self.rates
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

    static func waitingForRates(_ rates: CurrencyRates = rates) -> (rig: InlineAnswerSessionTests.Rig, arrive: () -> Void) {
        let (opened, gate) = AsyncStream.makeStream(of: Void.self)
        let r = rig {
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
            return stillThere ? Self.rates : CurrencyRates(perDollar: ["USD": 1, "EUR": 0.9], fetchedAt: now)
        })
        await CurrencyRatesStoreTests.arrives(store)
        fails.withLock { $0 = false }
        time.withLock { $0 += 2 * 3600 }
        await withInterfaceLanguage("en") {
            let r = Self.rig { $0.currencyRates = store }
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

    @Test func aDownloadThatEndsWhileTheKeyIsHandledIsAnsweredToo() async {
        let store = CurrencyRatesStore(file: nil) { Self.rates }
        await CurrencyRatesStoreTests.arrives(store)
        await withInterfaceLanguage("en") {
            let r = Self.rig { $0.currencyRates = CurrencyRatesStore(file: nil) { throw URLError(.timedOut) } }
            r.start()
            r.host.type("300 USD")
            #expect(r.host.ghost == nil)
            r.host.session.services.currencyRates = store
            r.host.session.currencyRatesFollow("D", seen: nil)
            #expect(r.host.settle(timeout: 10) { r.host.ghost == " (≈ ¥2,100)" })
        }
    }

    @Test(arguments: [(" to TWD", 9), (" to nobody", 10), (" ", 10), (" and", 10), (" in ", 10), ("换成台币", 9), ("的", 10)])
    func namingATargetIsNotTurningTheAnswerDown(_ goesOn: String, notTaken: Int) async throws {
        let store = CurrencyRatesStore(file: nil) { Self.rates }
        await CurrencyRatesStoreTests.arrives(store)
        try await withInterfaceLanguage("en") {
            let r = Self.rig { $0.currencyRates = store }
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

    @Test func anEmailPutInIsNotSentToTheAIByItself() async {
        await withInterfaceLanguage("en") {
            let r = Self.rig {
                $0.accountMail = { "li@example.com" }
                $0.clipboardHistory = ClipboardHistoryServices(
                    state: { .recording },
                    items: { [ClipboardHistoryItem(text: "https://example.com/a?token=b", copiedAt: Platform.current.clock.now)] })
            }
            for typed in ["my email is", "link:"] {
                r.start()
                r.host.type(typed)
                r.take()
                #expect(r.host.document != typed)
                r.pauseEnds()
                #expect(r.model.requests.isEmpty, "\(typed)")
            }
            r.start()
            r.host.type("We ran 5 miles")
            r.take()
            r.pauseEnds()
            #expect(r.model.requests.count == 1, "other answers are gone on from, as before")
        }
    }

    @Test(arguments: [true, false]) func ratesThatArriveAfterAClickElsewhereShowNothing(clicks: Bool) async {
        await withInterfaceLanguage("en") {
            let (r, arrive) = Self.waitingForRates(), clickedAt = Locked<TimeInterval?>(initialState: nil), clock = r.clock
            r.host.session.services.buttonUsedWithin = { seconds in clickedAt.withLock { $0 }.map { clock.now - $0 <= seconds } ?? false }
            r.host.document = "500 EUR\n"
            r.host.caretOffset = 8
            r.host.type("300 USD")
            clock.advance(1)
            if clicks { clickedAt.withLock { $0 = clock.now } }
            r.host.caretOffset = 7
            clock.advance(1)
            arrive()
            #expect(r.host.settle(timeout: clicks ? 0.5 : 10) { r.host.ghost != nil } == !clicks, "\(r.host.ghost ?? "nothing")")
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

    @Test func noEmailWithoutASignIn() async {
        await withInterfaceLanguage("en") {
            let r = Self.rig { $0.accountMail = { "li@example.com" } }
            r.start()
            Self.update(.routed(nil, lookup: r.host.session.autocomplete.routeLookup), to: r.host)
            r.host.type("my email is")
            #expect(r.host.ghost == nil)
        }
    }

    @Test func noEmailOnceTheServiceSaysSignedOut() async {
        await withInterfaceLanguage("en") {
            let asked = Locked(initialState: 0)
            let r = Self.rig {
                $0.accountMail = {
                    asked.withLock { $0 += 1 }
                    return "li@example.com"
                }
            }
            r.start()
            r.store.cloudFailed(ProviderError.signedOut, uptime: r.clock.now)
            r.host.type("my email is")
            #expect(r.host.ghost == nil && asked.withLock { $0 } == 0)
            r.store.cloudAccountChanged()
            r.start()
            r.host.type("my email is")
            #expect(r.host.ghost == " li@example.com")
        }
    }

    static func update(_ update: AutocompleteUpdate, to host: FakeHost) {
        host.send(.task(TaskID(slot: nil, serial: 0), .suggested(update)))
    }

    @Test func theLastAccountsEmailIsNotPutInAfterASwitch() async {
        await withInterfaceLanguage("en") {
            let mail = Locked(initialState: "alice@example.com")
            let r = Self.rig { $0.accountMail = { mail.withLock { $0 } } }
            r.start()
            r.host.type("my email is")
            #expect(r.host.ghost == " alice@example.com")
            mail.withLock { $0 = "lice@example.com" }
            r.clock.advance(0.2)
            #expect(!r.host.press(InlineAnswerSessionTests.tab) && r.host.ghost == nil && r.host.document == "my email is")
        }
    }

    enum Gone: CaseIterable { case cleared, stopped, old, fromTheFuture, nothing }

    @Test(arguments: Gone.allCases) func aLinkNoLongerInTheHistoryIsNotPutIn(gone: Gone) async {
        await withInterfaceLanguage("en") {
            let (link, copiedAt) = ("https://example.com/a", Platform.current.clock.now)
            let state = Locked<Gone?>(initialState: nil)
            let r = Self.rig {
                $0.clipboardHistory = ClipboardHistoryServices(
                    state: { state.withLock { $0 } == .stopped ? .notAllowed : .recording },
                    items: { state.withLock { $0 } == .cleared ? [] : [ClipboardHistoryItem(text: link, copiedAt: copiedAt)] },
                    now: { copiedAt.addingTimeInterval(state.withLock { $0 == .old ? 3 * 3600 : $0 == .fromTheFuture ? -3600 : 0 }) })
            }
            r.host.document = "\nnext line"
            r.host.caretOffset = 0
            r.host.focus()
            r.host.type("link:")
            #expect(r.host.ghost == " " + link)
            state.withLock { $0 = gone }
            r.clock.advance(0.2)
            #expect(r.host.press(InlineAnswerSessionTests.tab) == (gone == .nothing))
            #expect(r.host.ghost == nil && r.host.document == "link:" + (gone == .nothing ? " " + link : "") + "\nnext line")
        }
    }

    @Test func nothingWaitsForASignInThatIsNotLookedUp() async {
        await withInterfaceLanguage("en") {
            let r = InlineAnswerSessionTests().rig(change: { $0.cloudAutocompleteMac = nil }) {
                $0.currencyRates = CurrencyRatesStore(file: nil) { Self.rates }
            }
            r.start()
            r.host.type("300 USD")
            #expect(r.host.session.autocomplete.ratesWaitForRoute == nil)
            let pending = Self.rig { $0.currencyRates = CurrencyRatesStore(file: nil) { Self.rates } }
            pending.start()
            pending.host.session.autocomplete.fastRoute = nil
            pending.host.type("300 USD")
            #expect(pending.host.session.autocomplete.ratesWaitForRoute != nil)
            pending.host.send(.blur)
            #expect(pending.host.session.autocomplete.ratesWaitForRoute == nil)
        }
    }

    @Test(arguments: [true, false]) func anEmailAlreadyUpIsNotPutInAfterASignOut(serviceSays: Bool) async {
        await withInterfaceLanguage("en") {
            let mail = Locked<String?>(initialState: "li@example.com")
            let r = Self.rig { $0.accountMail = { mail.withLock { $0 } } }
            r.start()
            r.host.type("my email is")
            #expect(r.host.ghost == " li@example.com")
            if serviceSays {
                Self.update(.answered(.failure(ProviderError.signedOut), request: 0), to: r.host)
                #expect(r.host.ghost == nil)
            } else {
                mail.withLock { $0 = nil }
            }
            r.clock.advance(0.2)
            #expect(!r.host.press(InlineAnswerSessionTests.tab), "Tab is the app's")
            #expect(r.host.ghost == nil && r.host.document == "my email is")
        }
    }

    @Test(arguments: [true, false]) func anAmountTypedBeforeTheSignInIsKnownGetsItsRates(signedIn: Bool) async {
        await withInterfaceLanguage("en") {
            let asked = Locked(initialState: 0)
            let r = Self.rig {
                $0.currencyRates = CurrencyRatesStore(file: nil) {
                    asked.withLock { $0 += 1 }
                    return Self.rates
                }
            }
            r.start()
            r.host.session.autocomplete.fastRoute = nil
            r.host.type("300 USD")
            #expect(!r.host.settle(timeout: 0.3) { asked.withLock { $0 } > 0 })
            Self.update(.routed(signedIn ? .cloud(.hosted) : nil, lookup: r.host.session.autocomplete.routeLookup), to: r.host)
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
                    return Self.rates
                }
            }
            let elsewhere = InlineAnswerSessionTests().rig(change: { $0.cloudAutocompleteMac = nil }) { $0.currencyRates = store() }
            elsewhere.start()
            elsewhere.host.type("300 USD")
            #expect(!elsewhere.host.settle(timeout: 0.5) { asked.withLock { $0 } > 0 } && elsewhere.host.ghost == nil)
            let signedOut = Self.rig { $0.currencyRates = store() }
            signedOut.start()
            signedOut.store.cloudFailed(ProviderError.signedOut, uptime: signedOut.clock.now)
            signedOut.host.type("300 USD")
            #expect(!signedOut.host.settle(timeout: 0.5) { asked.withLock { $0 } > 0 } && signedOut.host.ghost == nil)
        }
    }
}

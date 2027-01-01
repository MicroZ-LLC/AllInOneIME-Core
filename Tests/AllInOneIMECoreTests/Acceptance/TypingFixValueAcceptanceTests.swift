import AllInOneIMETestSupport
import Foundation
import Testing
@testable import AllInOneIMECore

enum FixedLines {
    typealias T = TypingFixPauses

    static let link = "https://example.com/wiki/Swift_(language)"

    struct Outcome {
        var shown: String?
        var document: String
        var edits: Int
        var requests: Int
    }

    static func rig(_ typed: String, _ told: String, on: Bool = true, region: String = "CN", account: String? = T.mail) -> T.Rig {
        let place = InlineAnswer.Place(timeZone: TimeZone(identifier: "Asia/Shanghai") ?? .gmt, region: region)
        let rates = CurrencyRatesStore(file: nil) { InlineAnswerMoreKindsTests.rates }
        let r = T.rig(told, on: on, account: account, change: { $0.uiLanguage = language(typed) }, services: {
            $0.inlineAnswerPlace = { place }
            $0.currencyRates = rates
        })
        rates.wanted {}
        r.host.settle(timeout: 10) { rates.current(now: Platform.current.clock.now) != nil }
        r.host.keepClipboardHistory()
        let now = Date()
        (r.host.clipboardNow, r.host.clipboardHistory) = (now, [ClipboardHistoryItem(text: link, copiedAt: now - 60)])
        return r
    }

    static func language(_ typed: String) -> String { typed.containsHan ? "zh-Hans" : "en" }

    static func outcome(_ typed: String, _ told: String, region: String = "CN", account: String? = T.mail) async -> Outcome {
        await withInterfaceLanguage(language(typed)) {
            let r = rig(typed, told, region: region, account: account), edits = Locked(initialState: 0)
            T.pause(r, typed)
            let shown = T.told(r)
            #expect(r.host.document == typed, "nothing changes without Tab")
            #expect(r.model.requests.allSatisfy { !$0.text.contains(T.mail) })
            r.host.inserted = { _ in edits.withLock { $0 += 1 } }
            r.clock.advance(0.5)
            r.host.press(FakeHost.tab)
            return Outcome(shown: shown, document: r.host.document, edits: edits.withLock { $0 }, requests: r.model.requests.count)
        }
    }

    static func byTheDevice(_ line: String, region: String = "CN") async -> String? {
        await withInterfaceLanguage(language(line)) {
            let r = rig(line, "", on: false, region: region)
            T.pause(r, line)
            return r.host.ghost
        }
    }

    static func expectNothing(_ typed: String, _ told: String, sourceLocation: SourceLocation = #_sourceLocation) async {
        let it = await outcome(typed, told)
        #expect(it.requests == 1, "\(typed) wasn't asked about", sourceLocation: sourceLocation)
        #expect(it.shown == nil, "\(typed) + \(told) shows \(it.shown ?? "")", sourceLocation: sourceLocation)
        #expect(it.document == typed && it.edits == 0, "\(told) gives \(it.document)", sourceLocation: sourceLocation)
    }

    static func expect(
        _ document: String, _ typed: String, _ told: String, region: String = "CN", account: String? = T.mail,
        sourceLocation: SourceLocation = #_sourceLocation
    ) async {
        let it = await outcome(typed, told, region: region, account: account)
        #expect(it.document == document, "\(it.requests) requests, shows \(it.shown ?? "nothing")", sourceLocation: sourceLocation)
        #expect(it.edits == 1, "\(typed) + \(told)", sourceLocation: sourceLocation)
    }

    static func expectTheFixAlone(
        _ document: String, _ typed: String, _ fix: String, _ beside: String = "", account: String? = T.mail,
        sourceLocation: SourceLocation = #_sourceLocation
    ) async {
        let it = await outcome(typed, "<fix>\(fix)</fix>" + beside, account: account)
        #expect(it.shown == fix, "\(typed) + \(beside) shows \(it.shown ?? "nothing")", sourceLocation: sourceLocation)
        #expect(it.document == document && it.edits == 1, "\(typed) + \(beside)", sourceLocation: sourceLocation)
    }
}

@Suite(.serialized) struct TypingFixValueAcceptanceTests {
    typealias T = FixedLines

    @Test(arguments: [
        ("把简历发给我，邮箱是", "mail"), ("Feel free to email me at", "mail"), ("老板的邮箱是", "mail"), ("文档在这里，你看是", "link"),
        ("总价 480 三个人平分每人", "480/3="), ("The bill is 480 for three, so each pays", "480/3="), ("今年 320 万，去年 256 万，同比涨了", "(320-256)/256="),
        ("The trail is 5 miles long, or about", "5 miles"), ("他 180 磅，换成公斤是", "180 pounds"), ("It's 70 degrees Fahrenheit out, which in Celsius is", "70°F"),
        ("这台相机 300 美元，折下来大概", "300 USD to CNY"), ("The camera is 300 USD, or about", "300 USD to CNY"),
        ("我三天前就交了，也就是", "in 3 days"), ("北京时间下午三点的会，纽约那边是", "3pm EST"), ("It runs from 9:30 to 11:15, so it lasts", "9:30-11:15"),
        ("今天的气温大概", "the weather"),
    ])
    func aValueWithoutAFixShowsNothing(_ typed: String, _ value: String) async { await T.expectNothing(typed, "<value>\(value)</value>") }

    @Test(arguments: [
        ("柏林下午四点的会，换成伦敦那边是", "<value>4pm CET</value><continuation>下午三点。</continuation>"),
        ("I was in from 9:15 to 17:50, a total of", "<continuation> 8 hours.</continuation><value>9:15-17:50</value>"),
        ("老板的邮箱是", "<value>mail</value><continuation>boss@example.com</continuation>"),
        ("The bill is 480 for three, so each pays", "<value>480/3=</value><continuation> 160.</continuation>"),
        ("今天的气温大概", "<continuation>二十度。</continuation><value>the weather</value>"),
    ])
    func whatStandsBesideAValueWithoutAFixShowsNothingEither(_ typed: String, _ told: String) async { await T.expectNothing(typed, told) }

    static let odd = [
        "in 0 days", "25:99-30:00", "9:30-", "-", "=", "/0=", "1/0=", "10^400=", "(((((1+1=", String(repeating: "(", count: 5000) + "1=",
        "USD to CNY", "300 XXX to CNY", "٣ miles", "°F", "🙂", "mail link", "→", "\u{0}", " ",
    ]

    @Test(arguments: odd) func oddValuesShowNothing(_ value: String) async {
        await T.expectNothing("还有 300 就到了，也就是", "<value>\(value)</value>")
    }

    @Test(arguments: odd) func oddValuesLeaveTheFixAlone(_ value: String) async {
        await T.expectTheFixAlone("我们再见，也就是", "我们在见，也就是", "在见→再见", "<value>\(value)</value>")
    }

    @Test(arguments: [("I'll see you ther", "ther→the"), ("I sent it to everyon", "everyon→everyone")])
    func aWordStillBeingTypedIsNoSlip(_ typed: String, _ fix: String) async { await T.expectNothing(typed, "<fix>\(fix)</fix>") }
}

@Suite(.serialized) struct TypingFixValueBesideAFixAcceptanceTests {
    typealias T = FixedLines

    @Test(arguments: [
        ("三个人一共480元，没人", "没人→每人", "480/3=", "三个人一共480元，每人"),
        ("teh bill is 480 for three, so each pays", "teh→the", "480/3=", "the bill is 480 for three, so each pays"),
        ("teh trail is 5 miles long, or about", "teh→the", "5 miles", "the trail is 5 miles long, or about"),
        ("这台相机在加税 300 美元，大概", "在加→再加", "300 USD to CNY", "这台相机再加税 300 美元，大概"),
        ("我们三天后在见，也就是", "在见→再见", "in 3 days", "我们三天后再见，也就是"),
        ("文档按排好了，你看是", "按排→安排", "link", "文档安排好了，你看是"),
        ("You will recieve it by mail at", "recieve→receive", "mail", "You will receive it by mail at"),
        ("今天按排好了，气温大概", "按排→安排", "二十度", "今天安排好了，气温大概"),
    ])
    func theValueIsNeverUsedOrShown(_ typed: String, _ fix: String, _ value: String, _ fixed: String) async {
        await T.expectTheFixAlone(fixed, typed, fix, "<value>\(value)</value>")
        await T.expectTheFixAlone(fixed, typed, fix, "<value>\(value)</value><continuation> and so on.</continuation>")
        await T.expectTheFixAlone(fixed, typed, fix, "<continuation> and so on.</continuation><value>\(value)</value>")
    }

    @Test(arguments: [
        ("发到我油箱：", "<fix>油箱→邮箱</fix><value>link</value>", "发到我邮箱：" + TypingFixPauses.mail),
        ("发到我油箱：", "<fix>油箱→邮箱</fix><value>480/3=</value><continuation>好的。</continuation>", "发到我邮箱：" + TypingFixPauses.mail),
        ("发到我油箱：", "<fix>油箱→邮箱</fix><continuation>好的。</continuation>", "发到我邮箱：" + TypingFixPauses.mail),
        ("文档连接：", "<fix>连接→链接</fix><value>mail</value>", "文档链接：" + FixedLines.link),
    ])
    func theDevicesAnswerComesWhateverTheModelTold(_ typed: String, _ told: String, _ whole: String) async { await T.expect(whole, typed, told) }

    @Test(arguments: [
        ("我的油箱是", "<fix>油箱→邮箱</fix><continuation>发给你了。</continuation>", "我的邮箱是发给你了。"),
        ("teh trail is 5 miles long, or about", "<fix>teh→the</fix><continuation> two hours.</continuation>",
         "the trail is 5 miles long, or about two hours."),
    ])
    func withNoneOfItsOwnAndNoValueToldTheContinuationComes(_ typed: String, _ told: String, _ whole: String) async {
        await T.expect(whole, typed, told, account: nil)
    }
}

@Suite(.serialized) struct TypingFixDevicesAnswerAcceptanceTests {
    typealias T = FixedLines

    static func expectTheDevicesAnswer(_ answer: String, behind fixed: String, _ typed: String, _ fix: String, region: String = "CN") async {
        let alone = await T.byTheDevice(fixed, region: region)
        #expect(alone == answer, "by itself the device answers \(alone ?? "nothing")")
        await T.expect(fixed + answer, typed, "<fix>\(fix)</fix>", region: region)
    }

    @Test(arguments: [
        ("我的油箱是", "油箱→邮箱", "我的邮箱是", TypingFixPauses.mail), ("Sure, my emial is", "emial→email", "Sure, my email is", " " + TypingFixPauses.mail),
        ("文档连接：", "连接→链接", "文档链接：", FixedLines.link), ("the trail is 5 mlies", "mlies→miles", "the trail is 5 miles", " (8 km)"),
        ("这台相机300没元", "没元→美元", "这台相机300美元", "（约 2100 元）"),
    ])
    func whatTheDeviceAnswersForTheCorrectedLineComesBehindTheFix(_ typed: String, _ fix: String, _ fixed: String, _ answer: String) async {
        await Self.expectTheDevicesAnswer(answer, behind: fixed, typed, fix)
    }

    @Test(arguments: [("teh bill is 480/3=", "160"), ("teh camera is 300 USD", " (≈ ¥2,100)"), ("teh trail is 5 miles", " (8 km)")])
    func aLineTheDeviceAnswersAlreadyIsAnsweredAsBeforeAndItsSlipStays(_ typed: String, _ answer: String) async {
        let it = await T.outcome(typed, "<fix>teh→the</fix>")
        #expect(it.shown == answer && it.requests == 0, "\(it.requests) requests, shows \(it.shown ?? "nothing")")
        #expect(it.document == typed + answer && it.edits == 1, "gives \(it.document)")
    }

    @Test(arguments: [
        ("发到我邮箱：", TypingFixPauses.mail), ("发到我邮箱:", TypingFixPauses.mail), ("发到我邮箱是", nil), ("给我邮箱：", nil), ("告诉我邮箱：", nil),
    ] as [(String, String?)])
    func myMailWithAColonAsksForTheUsersOwn(_ line: String, _ answer: String?) async {
        let shown = await T.byTheDevice(line)
        #expect(shown == answer, "shows \(shown ?? "nothing")")
    }

    @Test(arguments: [
        ("发到我油箱：", "发到我邮箱：", TypingFixPauses.mail), ("发到我油箱:", "发到我邮箱:", TypingFixPauses.mail), ("发到我油箱是", "发到我邮箱是", ""),
        ("给我油箱：", "给我邮箱：", ""), ("告诉我油箱：", "告诉我邮箱：", ""),
    ])
    func soItDoesBehindAFix(_ typed: String, _ fixed: String, _ answer: String) async {
        await T.expect(fixed + answer, typed, "<fix>油箱→邮箱</fix>")
    }

    @Test func anAmericanGetsMiles() async {
        await Self.expectTheDevicesAnswer(
            " (3.11 miles)", behind: "the trail is 5 kilometers", "the trail is 5 kiolmeters", "kiolmeters→kilometers", region: "US")
    }

    @Test(arguments: [
        ("我们夏周三", "夏周→下周", "我们下周三"), ("会议下午3点道5点", "点道→点到", "会议下午3点到5点"), ("初稿两周厚", "周厚→周后", "初稿两周后"),
    ])
    func daysTimesAndDurationsAreNeverAddedBehindAFix(_ typed: String, _ fix: String, _ fixed: String) async {
        let alone = await T.byTheDevice(fixed)
        #expect(alone != nil, "the device answers it without a slip")
        await T.expectTheFixAlone(fixed, typed, fix)
        await T.expectTheFixAlone(fixed, typed, fix, "<value>in 3 days</value><continuation>见。</continuation>")
    }

    @Test func aDayAsTheDevicesOnlyAnswerLeavesNoRoomForTheContinuation() async {
        await T.expectTheFixAlone("我们下周三", "我们夏周三", "夏周→下周", "<continuation>见。</continuation>")
    }

    @Test(arguments: ["", "<value>mail</value>", "<value>mail</value><continuation>boss@example.com</continuation>"], [
        ("老板的油箱是", "油箱→邮箱", "老板的邮箱是"), ("您发给我的油箱是", "油箱→邮箱", "您发给我的邮箱是"), ("他告诉我的油箱是", "油箱→邮箱", "他告诉我的邮箱是"),
        ("小王的油箱：", "油箱→邮箱", "小王的邮箱："), ("我的旧油箱是", "油箱→邮箱", "我的旧邮箱是"), ("My boss's emial is", "emial→email", "My boss's email is"),
        ("The link from my emial is", "emial→email", "The link from my email is"), ("What came to my emial is", "emial→email", "What came to my email is"),
    ])
    func someoneElsesMailIsNeverFilledIn(_ beside: String, _ line: (typed: String, fix: String, fixed: String)) async {
        await T.expectTheFixAlone(line.fixed, line.typed, line.fix, beside)
    }

    @Test(arguments: ["老板的油箱是", "您发给我的油箱是"]) func theUsersOwnMailIsNotPutInForSomeoneElses(_ typed: String) async {
        let it = await T.outcome(typed, "<fix>油箱→邮箱</fix><continuation>这个。</continuation>")
        #expect(it.shown?.contains(TypingFixPauses.mail) == false && !it.document.contains(TypingFixPauses.mail))
    }
}

@Suite(.serialized) struct TypingFixOwnMailAcceptanceTests {
    typealias T = TypingFixPauses

    @Test func theMailIsNotKeptWithTheSuggestion() async throws {
        try await T.english {
            let r = T.rig(T.mailFix, account: T.mail)
            T.pause(r, T.slip)
            T.expectShown(r, ["油箱", "邮箱", T.mail])
            let suggestion = try #require(r.host.session.autocomplete.suggestion)
            #expect(suggestion.kept?.text.contains(T.mail) != true)
        }
    }

    @Test(arguments: [nil, "wang@example.com"]) func theSamePauseAfterASignOutOrSwitchHasNoOldMail(_ next: String?) async {
        await T.english {
            let account = Locked<String?>(initialState: T.mail)
            let r = T.rig(T.mailFix, services: { $0.accountMail = { account.withLock { $0 } } })
            T.pause(r, T.slip)
            T.expectShown(r, ["油箱", "邮箱", T.mail])
            account.withLock { $0 = next }
            T.pause(r, T.slip)
            T.expectShown(r, ["油箱", "邮箱"] + (next.map { [$0] } ?? []))
            #expect(T.told(r)?.contains(T.mail) != true)
            r.take()
            #expect(r.host.document == "我的邮箱是" + (next ?? ""))
            #expect(r.model.requests.allSatisfy { !$0.text.contains("@example.com") })
        }
    }

    @Test(arguments: [nil, "wang@example.com"]) func aMailAlreadyUpIsNotPutInAfterASignOutOrSwitch(_ next: String?) async {
        await T.english {
            let account = Locked<String?>(initialState: T.mail)
            let r = T.rig(T.mailFix, services: { $0.accountMail = { account.withLock { $0 } } })
            T.pause(r, T.slip)
            T.expectShown(r, ["油箱", "邮箱", T.mail])
            account.withLock { $0 = next }
            r.clock.advance(0.5)
            r.host.press(FakeHost.tab)
            #expect(!r.host.document.contains(T.mail) && r.host.ghost == nil)
        }
    }
}

@Suite(.serialized) struct TypingFixUnknownFieldAcceptanceTests {
    typealias T = TypingFixPauses

    static func shown(_ app: String = "com.example.editor", after: String = "", secureInput: @escaping @Sendable () -> Bool = { false }) -> T.Rig {
        let r = T.rig(T.sentFix, services: { $0.secureInputActive = secureInput })
        r.host.app = app
        (r.host.cannotTellPasswordField, r.host.readsWhatIsWanted) = (true, true)
        T.pause(r, T.slip, after: after)
        T.expectShown(r, ["油箱", "邮箱", "发给你了。"])
        return r
    }

    static func expectTabDoesNothing(_ r: T.Rig, sourceLocation: SourceLocation = #_sourceLocation) {
        let before = r.host.document
        r.clock.advance(0.5)
        r.host.press(FakeHost.tab)
        #expect(r.host.document == before, sourceLocation: sourceLocation)
        #expect(r.store.metrics.accepted == 0, sourceLocation: sourceLocation)
    }

    @Test(arguments: ["com.example.editor", "com.google.Chrome", "com.tinyspeck.slackmacgap"], ["", "\n下一行的油箱"])
    func tabWorksWithTextAndCaretUnchanged(_ app: String, _ after: String) async {
        await T.english {
            let r = Self.shown(app, after: after)
            r.take()
            #expect(r.host.document == "我的邮箱是发给你了。" + after && r.host.ghost == nil)
        }
    }

    @Test(arguments: [true, false]) func notWithSecureInputOn(toldByTheField: Bool) async {
        await T.english {
            let secure = Locked(initialState: false), r = Self.shown(secureInput: { secure.withLock { $0 } })
            if toldByTheField { r.host.secure = true } else { secure.withLock { $0 = true } }
            Self.expectTabDoesNothing(r)
        }
    }

    @Test func notInAFieldToldToBeAPasswordField() async {
        await T.english {
            let r = Self.shown()
            (r.host.cannotTellPasswordField, r.host.passwordField) = (false, true)
            r.host.send(.passwordField(true, focus: r.host.session.fieldSession))
            Self.expectTabDoesNothing(r)
        }
    }

    @Test func aFieldToldToBeAPasswordFieldFromTheStartShowsNothing() async {
        await T.english {
            let r = T.rig(T.sentFix)
            (r.host.passwordField, r.host.readsWhatIsWanted) = (true, true)
            T.pause(r, T.slip)
            #expect(r.host.ghost == nil && r.model.requests.isEmpty)
            Self.expectTabDoesNothing(r)
        }
    }

    @Test(arguments: [0, 2, 4]) func notWithAMovedCaret(_ caret: Int) async {
        await T.english {
            let r = Self.shown()
            r.host.caretOffset = caret
            Self.expectTabDoesNothing(r)
        }
    }

    @Test(arguments: ["他的油箱是", "我的邮箱是", "您好我的油箱是", ""]) func notWithAnotherText(_ now: String) async {
        await T.english {
            let r = Self.shown()
            (r.host.document, r.host.caretOffset) = (now, now.utf16.count)
            Self.expectTabDoesNothing(r)
        }
    }
}

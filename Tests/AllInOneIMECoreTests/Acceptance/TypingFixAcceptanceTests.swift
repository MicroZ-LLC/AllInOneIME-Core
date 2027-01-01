import Foundation
#if canImport(FoundationNetworking)
import FoundationNetworking
#endif
import Testing
@testable import AllInOneIMECore
import AllInOneIMETestSupport

enum TypingFixPauses {
    typealias Rig = InlineAnswerSessionTests.Rig

    static let mail = "chen@example.com"
    static let mailFix = "<fix>油箱→邮箱</fix><value>mail</value>"
    static let sentFix = "<fix>油箱→邮箱</fix><continuation>发给你了。</continuation>"
    static let slip = "我的油箱是"
    static let delete = KeyEvent(keyCode: VirtualKey.delete, characters: "\u{7F}")

    static func rig(_ answer: String, on: Bool = true, account: String? = nil, change: (inout Config) -> Void = { _ in },
                    services adjust: (inout SessionServices) -> Void = { _ in }) -> Rig {
        InlineAnswerSessionTests().rig(suggests: answer, change: change) { services in
            services.fixesTypedSlips = on
            services.accountMail = { account }
            adjust(&services)
        }
    }

    static func pause(_ r: Rig, _ before: String, after: String = "") {
        let last = before.suffix(1)
        r.host.document = before.dropLast() + after
        r.host.caretOffset = String(before.dropLast()).utf16.count
        r.host.focus()
        r.host.type(String(last))
        r.pauseEnds()
    }

    static func told(_ r: Rig) -> String? { r.host.ghost?.filter { $0 != "\u{2063}" } }

    static func expectShown(_ r: Rig, _ parts: [String], sourceLocation: SourceLocation = #_sourceLocation) {
        guard let shown = told(r) else {
            Issue.record("nothing shows", sourceLocation: sourceLocation)
            return
        }
        var rest = shown[...]
        for part in parts {
            guard let place = rest.range(of: part) else {
                Issue.record("\(part) isn't in its place in \(shown)", sourceLocation: sourceLocation)
                return
            }
            rest = rest[place.upperBound...]
        }
    }

    static func answers(_ r: Rig, _ text: String) {
        r.clock.advance(1)
        r.host.fireTimers { if case .autocomplete = $0 { true } else { false } }
        r.host.settle(timeout: 5) { r.model.waiting == 1 }
        r.model.release(text)
        r.host.settle(timeout: 5) { r.host.session.autocomplete.asked == nil }
    }

    static func english(_ body: () throws -> Void) async rethrows { try await withInterfaceLanguage("en") { try body() } }
}

@Suite(.serialized)
struct TypingFixAcceptanceTests {
    typealias T = TypingFixPauses

    @Test func oneRequestOneTabOneEdit() async {
        await T.english {
            let r = T.rig(T.mailFix, account: T.mail), edits = Locked(initialState: 0)
            T.pause(r, T.slip)
            #expect(r.model.requests.count == 1)
            #expect(r.model.requests.allSatisfy { !$0.text.contains(T.mail) })
            T.expectShown(r, ["油箱", "邮箱", T.mail])
            #expect(r.host.document == T.slip, "nothing changes without Tab")
            r.host.inserted = { _ in edits.withLock { $0 += 1 } }
            r.take()
            #expect(r.host.document == "我的邮箱是" + T.mail && r.host.ghost == nil)
            #expect(edits.withLock { $0 } == 1)
            #expect(r.host.caret == r.host.document.utf16.count)
            r.pauseEnds()
            #expect(r.model.requests.count == 1, "the address isn't sent by itself")
        }
    }

    @Test func offEverythingIsAsBefore() async {
        await T.english {
            let r = T.rig("<continuation>发给你了。</continuation>", on: false)
            T.pause(r, T.slip)
            #expect(r.host.ghost == "发给你了。")
            #expect(r.model.requests.allSatisfy { !$0.system.contains("<fix>") && !$0.system.contains("<value>") })
            r.take()
            #expect(r.host.document == T.slip + "发给你了。")
        }
    }

    @Test(arguments: [
        "👨‍👩‍👧‍👦 cafe\u{301} 🇨🇳 我的油箱是", "我的油箱👍🏽是", "油箱 e\u{301}👩🏽‍💻是", "第一行油箱\n我的油箱是", "油箱\r\n👍🏽我的油箱是",
        "a→b <fix> </value> 我的油箱是", "<fix>电话→店话</fix> 我的油箱是",
    ])
    func onlyTheSlipOfTheCaretsLineChanges(_ before: String) async throws {
        try await T.english {
            let r = T.rig(T.sentFix), after = "\n下一行的油箱 👍🏽"
            T.pause(r, before, after: after)
            T.expectShown(r, ["油箱", "邮箱", "发给你了。"])
            r.take()
            let slip = try #require(before.range(of: "油箱", options: .backwards))
            let whole = before.replacingCharacters(in: slip, with: "邮箱") + "发给你了。"
            #expect(r.host.document == whole + after)
            #expect(r.host.caret == whole.utf16.count)
        }
    }

    @Test func twoSlips() async {
        await T.english {
            let r = T.rig("<fix>油箱→邮箱</fix><fix>电化→电话</fix><continuation>都发你了。</continuation>")
            T.pause(r, "我的油箱和电化")
            T.expectShown(r, ["油箱", "邮箱", "电化", "电话", "都发你了。"])
            r.take()
            #expect(r.host.document == "我的邮箱和电话都发你了。")
        }
    }

    @Test func aLatinSlip() async {
        await T.english {
            let r = T.rig("<fix>recieve→receive</fix><continuation> the parcel today.</continuation>")
            T.pause(r, "I will recieve")
            T.expectShown(r, ["recieve", "receive", "the parcel today."])
            r.take()
            #expect(r.host.document == "I will receive the parcel today.")
        }
    }

    @Test(arguments: [T.sentFix, "<fix>油箱→邮箱</fix><fix>我得→我的</fix>" + "<value>mail</value>"])
    func anAnswerCutOffAnywherePutsNoTagIn(_ whole: String) async {
        await T.english {
            for length in 1..<whole.count {
                let cut = String(whole.prefix(length)), r = T.rig(cut)
                T.pause(r, T.slip)
                guard let shown = T.told(r) else { continue }
                #expect(!shown.contains("<") && !shown.contains(">"), "\(cut) shows \(shown)")
                #expect(shown.contains("油箱→邮箱"), "\(cut) shows \(shown)")
                r.take()
                #expect("我的邮箱是发给你了。".hasPrefix(r.host.document), "\(cut) gives \(r.host.document)")
            }
        }
    }

    @Test(arguments: [
        ("我的油箱是", "<fix>电化→电话</fix>"), ("油箱和我的油箱是", "<fix>油箱→邮箱</fix>"), ("我的油箱\n地址是", "<fix>油箱→邮箱</fix>"),
        ("我住在3号楼", "<fix>3号→4号</fix>"), ("我有三个苹果", "<fix>三个→山个</fix>"), ("我的油箱是", "<fix>油箱→油桶</fix>"),
        ("我的油箱是", "<fix>油箱→邮箱地址</fix>"), ("我的油箱是", "<fix>油箱→邮箱→信箱</fix>"), ("我的油箱是", "<fix></fix>"),
        ("我的油箱是", "<fix>油箱→油箱</fix>"), ("我的油箱是", "<fix>油箱→邮箱</fix><fix>没有→煤油</fix>"),
        ("tehran is the capital", "<fix>teh→the</fix>"), ("the plan is redy", "<fix>redy→finished</fix>"),
    ])
    func aFixThatCannotBeCheckedShowsNothing(_ before: String, _ fix: String) async {
        await T.english {
            let r = T.rig(fix + "<continuation>发给你了 and so on.</continuation>")
            T.pause(r, before)
            #expect(r.host.ghost == nil)
            r.clock.advance(0.5)
            r.host.press(FakeHost.tab)
            #expect(r.host.document == before)
        }
    }

    @Test func aWordStandingTwiceOverlappingIsNotThereOnce() async {
        await T.english {
            let r = T.rig("<fix>试试→事试</fix><continuation>看。</continuation>")
            T.pause(r, "我们试试试")
            #expect(r.host.ghost == nil)
        }
    }

    @Test func aSecondFixMayNotUndoTheFirst() async {
        await T.english {
            let r = T.rig("<fix>油箱→邮箱</fix><fix>邮箱→油箱</fix><continuation>发给你了。</continuation>")
            T.pause(r, T.slip)
            #expect(r.host.ghost == nil, "邮箱 isn't in the text")
        }
    }

    @Test func fixesInARowMayNotAddUpToAnotherWord() async {
        await T.english {
            let r = T.rig("<fix>teh→the</fix><fix>the→then</fix><fix>then→than</fix><continuation> we go.</continuation>")
            T.pause(r, "And teh")
            #expect(r.host.ghost == nil, "neither the nor then is in the text")
        }
    }

    @Test func aLineLongerThanWhatIsReadMayHoldTheWordTwice() async {
        await T.english {
            let r = T.rig(T.sentFix)
            T.pause(r, "油箱" + String(repeating: "很长的一行字，", count: 230) + T.slip)
            #expect(r.host.ghost == nil)
        }
    }

    @Test(arguments: ["write to jon@recieve.com about", "see https://example.com/recieve for", "the recieve_count is"])
    func aPieceOfAnAddressOrANameInCodeIsNoWord(_ before: String) async {
        await T.english {
            let r = T.rig("<fix>recieve→receive</fix><continuation> more of it today.</continuation>")
            T.pause(r, before)
            #expect(r.host.ghost == nil)
        }
    }

    @Test func aTagTheContinuationItselfHoldsIsNotCutOut() async {
        await T.english {
            let r = T.rig("<continuation> as <value>5 miles</value> in the file.</continuation>")
            T.pause(r, "Write the distance")
            let shown = r.host.ghost ?? ""
            #expect(shown.isEmpty || shown.contains("in the file"), "shows \(shown)")
        }
    }
}

@Suite(.serialized)
struct TypingFixKeysAcceptanceTests {
    typealias T = TypingFixPauses

    @Test(arguments: [
        ("我的邮箱是", 5), ("您好我的油箱是", 7), ("他的油箱是", 5), ("我的油箱是呀", 5), ("我的油箱是呀", 6), ("", 0), ("我的油箱", 4),
        ("我的油箱是\n第二行", 5),
    ])
    func aFieldThatChangedIsLeftAlone(_ now: String, _ caret: Int) async {
        await T.english {
            let r = T.rig(T.sentFix)
            T.pause(r, T.slip)
            #expect(r.host.ghost != nil)
            (r.host.document, r.host.caretOffset) = (now, caret)
            r.clock.advance(0.5)
            r.host.press(FakeHost.tab)
            #expect(r.host.document == now && r.host.ghost == nil)
        }
    }

    @Test func aClickBetweenLeavesTheTextAlone() async {
        await T.english {
            let clicked = Locked(initialState: false)
            let r = T.rig(T.sentFix, services: { $0.buttonUsedWithin = { _ in clicked.withLock { $0 } } })
            T.pause(r, T.slip)
            #expect(r.host.ghost != nil)
            clicked.withLock { $0 = true }
            r.clock.advance(0.5)
            #expect(!r.host.press(FakeHost.tab), "Tab is the app's")
            #expect(r.host.document == T.slip && r.host.ghost == nil)
        }
    }

    @Test(arguments: ["油", "发", "x", " ", "\u{2063}"]) func typingOnTakesItDown(_ key: String) async {
        await T.english {
            let r = T.rig(T.sentFix)
            T.pause(r, T.slip)
            #expect(r.host.ghost != nil)
            r.host.type(key)
            #expect(r.host.ghost == nil && r.host.document.hasPrefix(T.slip))
        }
    }

    @Test func tabRightAfterItShowsIsTheApps() async {
        await T.english {
            let r = T.rig(T.sentFix)
            T.pause(r, T.slip)
            r.clock.advance(0.05)
            #expect(!r.host.press(FakeHost.tab))
            #expect(r.host.document == T.slip && r.host.ghost == nil)
        }
    }

    @Test(arguments: [T.sentFix, "<fix>油箱→邮箱</fix><continuation>已经填好了。</continuation>"])
    func escapeWavesTheFixAwayAlsoAtTheNextPause(_ next: String) async {
        await T.english {
            let r = T.rig("")
            r.model.hold = true
            r.start("我的油箱")
            r.host.type("是")
            T.answers(r, T.sentFix)
            #expect(r.host.ghost != nil)
            #expect(r.host.press(FakeHost.escape) && r.host.ghost == nil && r.host.document == T.slip)
            r.host.press(T.delete)
            r.host.document.removeLast()
            r.host.type("是")
            T.answers(r, next)
            #expect(r.host.ghost == nil, "the same fix again")
        }
    }

    @Test func undoRightAfterTabIsTheAppsAndCounted() async {
        await T.english {
            let r = T.rig(T.sentFix)
            T.pause(r, T.slip)
            r.take()
            #expect(r.store.metrics.accepted == 1)
            #expect(!r.host.press(InlineAnswerSessionTests.undo))
            #expect(r.store.metrics.accepted == 0 && r.store.metrics.undone == 1)
            #expect(r.host.document == "我的邮箱是发给你了。")
        }
    }

    @Test func undoAfterATabThatChangedNothingCountsNothing() async {
        await T.english {
            let r = T.rig(T.sentFix)
            T.pause(r, T.slip)
            r.host.document = "我的邮箱是"
            r.clock.advance(0.5)
            r.host.press(FakeHost.tab)
            #expect(r.store.metrics.accepted == 0, "nothing was put in")
        }
    }

    @Test func theLettersOfTheSlipAreForgotten() async {
        await T.english {
            let r = T.rig("<fix>recieve→receive</fix>")
            r.start("I will ")
            r.host.type("recieve")
            r.pauseEnds()
            r.take()
            #expect(r.host.document == "I will receive")
            #expect(!r.host.session.suggesting.token.contains("recieve"))
        }
    }
}

@Suite(.serialized)
struct TypingFixPrivacyAcceptanceTests {
    typealias T = TypingFixPauses

    static let key = "AKIAIOSFODNN7EXAMPLE"

    @Test func aSecretBesideTheSlipStaysHereAndInPlace() async {
        await T.english {
            let r = T.rig(T.sentFix, change: { $0.redaction.enabled = true })
            T.pause(r, "密钥 \(Self.key) 我的油箱是")
            #expect(r.model.requests.count == 1 && r.model.requests.allSatisfy { !$0.text.contains(Self.key) })
            T.expectShown(r, ["油箱", "邮箱", "发给你了。"])
            r.take()
            #expect(r.host.document == "密钥 \(Self.key) 我的邮箱是发给你了。")
        }
    }

    @Test func theAddressGoesNoFurtherThanAnInlineAnswersDoes() async {
        await T.english {
            let sent = [T.slip, "我的邮箱是"].map { typed -> Bool in
                let r = T.rig(T.mailFix, account: T.mail)
                T.pause(r, typed)
                r.take()
                #expect(r.host.document == "我的邮箱是" + T.mail)
                r.host.type("，")
                r.pauseEnds()
                return r.model.requests.contains { $0.text.contains(T.mail) }
            }
            #expect(sent[0] == sent[1], "with the fix \(sent[0]), as an inline answer \(sent[1])")
        }
    }

    @Test func aFixToldBehindTheValueStillCounts() async {
        await T.english {
            let r = T.rig("", account: T.mail)
            r.model.hold = true
            r.start("我的油箱")
            r.host.type("是")
            r.clock.advance(1)
            r.host.fireTimers { if case .autocomplete = $0 { true } else { false } }
            r.host.settle(timeout: 5) { r.model.waiting == 1 }
            let chunks = ["<value>mail</value>", "<fix>油箱→邮箱</fix>"].map { Data("data: {\"text\":\"\($0)\"}\n\n".utf8) }
            r.model.release(StubURLProtocol.Response(status: 200, headers: ["Content-Type": "text/event-stream"],
                                                     chunks: chunks + [Data("data: {\"stop\":\"end_turn\"}\n\n".utf8)]))
            r.host.settle(timeout: 5) { r.host.session.autocomplete.asked == nil }
            #expect(T.told(r).map { $0.contains("邮箱") } ?? true, "shows \(T.told(r) ?? "")")
        }
    }

    @Test func aPasswordFieldAsksNothing() async {
        await T.english {
            let r = T.rig(T.sentFix)
            r.host.secure = true
            T.pause(r, T.slip)
            #expect(r.model.requests.isEmpty && r.host.ghost == nil)
        }
    }

    @Test func aFieldThatTellsNoTextShowsNothing() async {
        await T.english {
            let r = T.rig(T.sentFix)
            r.host.tellsNoText = true
            r.start()
            for character in T.slip {
                var context = r.host.context
                (context.text, context.read) = (nil, context.read.subtracting(.text))
                r.host.press(KeyEvent(keyCode: 0, characters: String(character)), with: context)
            }
            r.pauseEnds()
            #expect(r.host.ghost == nil, "\(r.model.requests.count) requests")
        }
    }

    @Test func aTypedSumIsAnsweredHereWithoutARequestAndItsLineStays() async {
        await T.english {
            let r = T.rig("<fix>没人→每人</fix>")
            T.pause(r, "三个人一共480元，没人480/3=")
            #expect(r.host.ghost == "160" && r.model.requests.isEmpty)
            r.take()
            #expect(r.host.document == "三个人一共480元，没人480/3=160")
        }
    }

    @Test func aLinkGoneFromTheClipboardIsNotPutIn() async {
        await T.english {
            let r = T.rig("<fix>连接→链接</fix>"), now = Date()
            r.host.keepClipboardHistory()
            (r.host.clipboardNow, r.host.clipboardHistory) = (now, [ClipboardHistoryItem(text: InlineAnswer082.link, copiedAt: now - 60)])
            T.pause(r, "文档连接：")
            T.expectShown(r, ["连接", "链接", InlineAnswer082.link])
            #expect(r.model.requests.allSatisfy { !$0.text.contains("example.com/a/plan") })
            r.host.clipboardHistory = []
            r.clock.advance(0.5)
            r.host.press(FakeHost.tab)
            #expect(!r.host.document.contains(InlineAnswer082.link), "as an inline answer's link")
        }
    }
}

@Suite struct TypingFixSlipAcceptanceTests {
    @Test(arguments: [
        ("油箱", "邮箱"), ("在见", "再见"), ("按排", "安排"), ("teh", "the"), ("recieve", "receive"), ("tommorow", "tomorrow"), ("becuase", "because"),
    ])
    func aSlip(_ wrong: String, _ right: String) { #expect(TypingFix(wrong: wrong, right: right).isASlip) }

    @Test(arguments: [
        ("買賣", "买卖"), ("后来", "後来"), ("裏面", "裡面"), ("乾净", "干净"), ("週末", "周末"), ("隻有", "只有"), ("看著", "看着"), ("臺湾", "台湾"),
        ("喫饭", "吃饭"), ("妳好", "你好"), ("鍾头", "钟头"), ("什麽", "什么"), ("佈置", "布置"), ("羣里", "群里"), ("爲了", "为了"),
    ])
    func onlyAnotherWayToWriteTheSameCharacterIsNoSlip(_ wrong: String, _ right: String) {
        #expect(!TypingFix(wrong: wrong, right: right).isASlip)
        #expect(!TypingFix(wrong: right, right: wrong).isASlip)
    }

    @Test(arguments: [("油箱", "邮件"), ("不买了", "不来了"), ("好吃", "少吃"), ("开会", "拍会"), ("东面", "单面"), ("很北", "很累")])
    func whatOnlyRhymesDoesNotSoundTheSame(_ wrong: String, _ right: String) {
        #expect(!TypingFix(wrong: wrong, right: right).isASlip)
    }

    @Test(arguments: [("两个", "俩个"), ("三", "山"), ("第5", "第6"), ("nine", "mine"), ("five", "fire"), ("ten", "tan")])
    func aNumberIsNeverChanged(_ wrong: String, _ right: String) { #expect(!TypingFix(wrong: wrong, right: right).isASlip) }

    @Test(arguments: [("aabbcc", "abc"), ("comitee", "committee"), ("cat", "dog")])
    func moreThanOneSlipOfTheKeysIsNoSlip(_ wrong: String, _ right: String) { #expect(!TypingFix(wrong: wrong, right: right).isASlip) }

    @Test(arguments: [("Marc", "Mark"), ("Jon", "John"), ("Teh", "the")])
    func aNameOrACapitalIsKept(_ wrong: String, _ right: String) { #expect(!TypingFix(wrong: wrong, right: right).isASlip) }

    @Test(arguments: [("油箱地址电画", "邮箱第只电话"), ("油箱", "邮")])
    func threeChangedOrAnotherLengthIsNoSlip(_ wrong: String, _ right: String) { #expect(!TypingFix(wrong: wrong, right: right).isASlip) }
}

@Suite(.serialized)
struct TypingFixSecondPassAcceptanceTests {
    typealias T = TypingFixPauses

    static func withoutText(_ r: T.Rig) -> FieldContext {
        var context = r.host.context
        (context.text, context.read) = (nil, context.read.subtracting(.text))
        return context
    }

    @Test(arguments: [
        "<continuation><fix>油箱→邮箱</fix>发给你了。</continuation>", "<continuation><value>mail</value></continuation>",
        "<fix>油箱→邮箱</fix><continuation><value>480/3=</value></continuation>", "<continuation>发给你了，<fix>油箱→邮箱</fix>",
    ])
    func tagsWrittenInsideTheContinuationAreNeverShown(_ answer: String) async {
        await T.english {
            let r = T.rig(answer)
            T.pause(r, T.slip)
            #expect(r.host.ghost?.contains("<") != true, "shows \(r.host.ghost ?? "")")
        }
    }

    @Test(arguments: [" the <value> tag in this file", " a <fix>b</fix> pair in this file", " <value>8080</value> in this file"])
    func offTheAnswerIsReadAsBefore(_ answer: String) async {
        await T.english {
            let r = T.rig(answer, on: false), before = "We should write"
            T.pause(r, before)
            #expect(r.host.ghost == Autocomplete.trimmed(answer, before: before))
        }
    }

    #if canImport(Darwin)
    static let countsWhatArrives = true
    #else
    static let countsWhatArrives = false
    #endif

    static func hold(_ r: T.Rig) -> Locked<StubURLProtocol?> {
        let held = Locked<StubURLProtocol?>(initialState: nil)
        r.model.http.answers { request, loading in
            guard request.url?.host == HostedService.host else { return false }
            held.withLock { $0 = loading }
            return true
        }
        return held
    }

    static func send(_ text: String, on loading: StubURLProtocol, _ r: T.Rig) throws {
        let chunk = Data("data: {\"text\":\"\(text)\"}\n\n".utf8), url = try #require(loading.request.url)
        let head = try #require(HTTPURLResponse(
            url: url, statusCode: 200, httpVersion: "HTTP/1.1", headerFields: ["Content-Type": "text/event-stream"]))
        loading.client?.urlProtocol(loading, didReceive: head, cacheStoragePolicy: .notAllowed)
        loading.client?.urlProtocol(loading, didLoad: chunk)
        guard countsWhatArrives else { return }
        r.host.settle(timeout: 5) {
            r.host.session.autocomplete.asked == nil || (loading.task?.countOfBytesReceived ?? 0) >= Int64(chunk.count)
        }
    }

    @Test(arguments: [false, true]) func aFinishedAnswerCountsThoughTheStreamBreaksOffBehindIt(on: Bool) async throws {
        try await T.english {
            let r = T.rig("", on: on), held = Self.hold(r)
            r.start("We should mee")
            r.host.type("t")
            r.clock.advance(1)
            r.host.fireTimers { if case .autocomplete = $0 { true } else { false } }
            r.host.settle(timeout: 5) { held.withLock { $0 } != nil }
            let loading = try #require(held.withLock { $0 })
            try Self.send("<continuation> at noon.</continuation>", on: loading, r)
            if loading.isOpen { loading.client?.urlProtocol(loading, didFailWithError: URLError(.networkConnectionLost)) }
            r.host.settle(timeout: 5) { r.host.session.autocomplete.asked == nil }
            #expect(r.host.ghost == " at noon.")
        }
    }

    @Test(arguments: ["\u{200B}", "\u{FEFF}\n下一行", " \n\n下一行"]) func whatStandsBehindTheCaretUnseenDoesNotStopTheFix(_ after: String) async {
        await T.english {
            let r = T.rig(T.sentFix)
            T.pause(r, T.slip, after: after)
            #expect(r.host.ghost != nil)
            r.take()
            #expect(r.host.document == "我的邮箱是发给你了。" + after)
        }
    }

    @Test(arguments: [("\n第二行\n第三行", "\n第二行\n别的字"), ("", "\n\n"), ("\n第二行", "\n\n第二行")])
    func aChangeFurtherBehindTheCaretIsAChangeToo(_ then: String, _ now: String) async {
        await T.english {
            let r = T.rig(T.sentFix)
            T.pause(r, T.slip, after: then)
            #expect(r.host.ghost != nil)
            r.host.document = T.slip + now
            r.clock.advance(0.5)
            r.host.press(FakeHost.tab)
            #expect(r.host.document == T.slip + now)
        }
    }

    @Test(arguments: ["他的油箱是", "我的邮箱是"]) func aFieldThatTellsNoTextAtTabIsLeftAlone(_ now: String) async {
        await T.english {
            let r = T.rig(T.sentFix)
            T.pause(r, T.slip)
            r.host.document = now
            r.clock.advance(0.5)
            r.host.press(FakeHost.tab, with: Self.withoutText(r))
            #expect(r.host.document == now)
            #expect(r.store.metrics.accepted == 0, "nothing was put in")
        }
    }

    @Test(arguments: [T.slip, "他的油箱是"]) func aShellThatReadsOnlyWhatIsWanted(_ now: String) async {
        await T.english {
            let r = T.rig(T.sentFix)
            r.host.readsWhatIsWanted = true
            T.pause(r, T.slip)
            #expect(r.host.ghost != nil)
            r.host.document = now
            r.clock.advance(0.5)
            r.host.press(FakeHost.tab)
            #expect(r.host.document == (now == T.slip ? "我的邮箱是发给你了。" : now))
        }
    }

    @Test(arguments: ["https://example.com/wiki/Swift_(language)", "https://example.com/?token=YWJj=", "https://example.com/a"])
    func theWholeLinkGoesIn(_ link: String) async {
        await T.english {
            let r = T.rig("<fix>连接→链接</fix>"), now = Date()
            r.host.keepClipboardHistory()
            (r.host.clipboardNow, r.host.clipboardHistory) = (now, [ClipboardHistoryItem(text: link, copiedAt: now - 60)])
            T.pause(r, "文档连接：")
            r.take()
            #expect(r.host.document == "文档链接：" + link)
        }
    }

    @Test(arguments: ["你看 https://example.com/油箱 这里", "@油箱侠 你在吗", "附件是油箱.pdf 请看"])
    func aChineseWordInsideAnAddressAFileOrANameStays(_ before: String) async {
        await T.english {
            let r = T.rig(T.sentFix)
            T.pause(r, before)
            #expect(r.host.ghost == nil)
        }
    }

    @Test func fixesToldInAnotherOrderGoInTheirPlaces() async {
        await T.english {
            let r = T.rig("<fix>电化→电话</fix><fix>油箱→邮箱</fix><continuation>都发你了。</continuation>")
            T.pause(r, "👍🏽我的油箱和电化")
            r.take()
            #expect(r.host.document == "👍🏽我的邮箱和电话都发你了。")
        }
    }

    @Test func anAtSignBehindTheFixedWordIsOneBehindAnyWord() async {
        await T.english {
            let typed = T.rig("")
            typed.start("I will ")
            typed.host.type("receive@")
            let fixed = T.rig("<fix>recieve→receive</fix>")
            fixed.start("I will ")
            fixed.host.type("recieve")
            fixed.pauseEnds()
            fixed.take()
            fixed.host.type("@")
            #expect(fixed.host.document == typed.host.document)
            #expect((fixed.host.panel == nil) == (typed.host.panel == nil))
        }
    }

    @Test(arguments: [("伍佰", "舞佰"), ("陆仟", "录仟"), ("fourth", "forth"), ("fifth", "filth"), ("zero", "hero")])
    func theseAreNumbersToo(_ wrong: String, _ right: String) { #expect(!TypingFix(wrong: wrong, right: right).isASlip) }

    @Test(arguments: [
        ("牠", "它"), ("註", "注"), ("佔", "占"), ("唸", "念"), ("昇", "升"), ("溼", "湿"), ("菸", "烟"), ("牀", "床"), ("峯", "峰"), ("啓", "启"), ("祕", "秘"),
        ("盃", "杯"), ("徵", "征"), ("迴", "回"), ("暱", "昵"), ("掛", "挂"), ("綫", "线"), ("衆", "众"), ("託", "托"), ("麪", "面"),
    ])
    func anotherWayToWriteTheSameCharacter(_ one: String, _ other: String) {
        #expect(!TypingFix(wrong: one, right: other).isASlip && !TypingFix(wrong: other, right: one).isASlip)
    }
}

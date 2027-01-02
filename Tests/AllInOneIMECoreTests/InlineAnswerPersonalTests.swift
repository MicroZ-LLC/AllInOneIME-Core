import Foundation
import Testing
@testable import AllInOneIMECore
import AllInOneIMETestSupport

@Suite(.serialized) struct InlineAnswerPersonalTests {
    @Test func anEmailOrLinkTurnedDownIsNotKept() async {
        await withInterfaceLanguage("en") {
            let r = InlineAnswerMoreKindsTests.rig {
                $0.accountMail = { "li@example.com" }
                $0.clipboardHistory = ClipboardHistoryServices(
                    state: { .recording },
                    items: { [ClipboardHistoryItem(text: "https://example.com/a", copiedAt: Platform.current.clock.now)] })
            }
            for typed in ["my email is", "link:"] {
                r.start()
                r.host.type(typed)
                let kept = r.host.session.autocomplete.suggestion?.kept?.text
                #expect(kept?.contains("example") == false, "\(kept ?? "nothing")")
                #expect(r.host.press(InlineAnswerSessionTests.escape))
                r.start()
                r.host.type(typed)
                #expect(r.host.ghost == nil, "\(typed): turned down once")
            }
        }
    }

    @Test func anEmailPutInIsNotSentToTheAIByItself() async {
        await withInterfaceLanguage("en") {
            let r = InlineAnswerMoreKindsTests.rig {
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

    @Test(arguments: ["my email is", "s"], [true, false]) func anEmailThatIsStillLookedUpIsAnsweredWhenItComes(typed: String, found: Bool) async throws {
        try await AccountMailTests.withDefaults {
            await withInterfaceLanguage("en") {
                let mail = Locked<String?>(initialState: nil), (opened, gate) = AsyncStream.makeStream(of: Void.self)
                let r = InlineAnswerSessionTests().rig(
                    wantedOnly: true,
                    services: {
                        $0.accountMail = {
                            if let mail = mail.withLock({ $0 }) { return mail }
                            return AccountMail.current {
                                for await _ in opened { break }
                                if found { mail.withLock { $0 = "li@example.com" } }
                                return found
                            }
                        }
                    })
                r.start(String("my email is".dropLast(typed.count)))
                r.host.type(typed)
                r.pauseEnds()
                if r.host.ghost == nil { r.pauseEnds() }
                #expect(r.host.ghost == " and more.")
                gate.yield()
                let comes = r.host.settle(timeout: found ? 10 : 0.3) { r.host.ghost == " li@example.com" }
                #expect(comes == found, "\(r.host.ghost ?? "nothing")")
            }
        }
    }

    static func rigWithBoth(on: Bool = true) -> InlineAnswerSessionTests.Rig {
        InlineAnswerSessionTests().rig(change: { if !on { $0.cloudAutocompleteMac = nil } }) {
            $0.accountMail = { "li@example.com" }
            $0.clipboardHistory = ClipboardHistoryServices(
                state: { .recording }, items: { [ClipboardHistoryItem(text: "https://example.com/a", copiedAt: Platform.current.clock.now)] })
        }
    }

    static let personal = [("my email is", " li@example.com"), ("link:", " https://example.com/a")]

    @Test(arguments: personal, [true, false]) func onesAskedForBeforeTheSignInIsKnownComeUp(_ asked: (String, String), signedIn: Bool) async {
        await withInterfaceLanguage("en") {
            let r = Self.rigWithBoth()
            r.start()
            r.host.session.autocomplete.fastRoute = nil
            r.host.type(asked.0)
            #expect(r.host.ghost == nil)
            InlineAnswerMoreKindsTests.update(.routed(signedIn ? .cloud(.hosted) : nil, lookup: r.host.session.autocomplete.routeLookup), to: r.host)
            #expect(r.host.settle(timeout: signedIn ? 10 : 0.3) { r.host.ghost == asked.1 } == signedIn)
        }
    }

    @Test(arguments: personal) func noneWithoutASignInOrWhileTheSwitchShowsOff(_ asked: (String, String)) async {
        await withInterfaceLanguage("en") {
            let signedOut = Self.rigWithBoth(), elsewhere = Self.rigWithBoth(on: false), signedIn = Self.rigWithBoth()
            for r in [signedOut, elsewhere, signedIn] { r.start() }
            InlineAnswerMoreKindsTests.update(.routed(nil, lookup: signedOut.host.session.autocomplete.routeLookup), to: signedOut.host)
            for r in [signedOut, elsewhere, signedIn] { r.host.type(asked.0) }
            #expect(signedOut.host.ghost == nil && elsewhere.host.ghost == nil && signedIn.host.ghost == asked.1)
        }
    }

    @Test(arguments: [true, false]) func nothingPersonalIsLookedUpInAnAppWhereItIsOff(isOff: Bool) async {
        await withInterfaceLanguage("en") {
            let lookedUp = Locked(initialState: 0)
            let r = InlineAnswerSessionTests().rig(services: {
                $0.accountMail = {
                    lookedUp.withLock { $0 += 1 }
                    return "li@example.com"
                }
                $0.clipboardHistory = ClipboardHistoryServices(state: { .recording }, items: {
                    lookedUp.withLock { $0 += 1 }
                    return []
                })
            })
            r.host.app = isOff ? "com.microsoft.VSCode" : "com.tinyspeck.slackmacgap"
            r.start()
            for typed in ["my email is", " link:"] { r.host.type(typed) }
            #expect((lookedUp.withLock { $0 } == 0) == isOff)
        }
    }

    static let moves = [(typed: "there", clicks: true, comes: false), ("there", false, false), ("there, everyone", true, false), ("there, everyone", false, true)]

    @Test(arguments: ["my email is", "link:"], moves)
    func afterAClickOrAFewKeysNotInTheTextItIsNotAnswered(there: String, _ move: (typed: String, clicks: Bool, comes: Bool)) async {
        await withInterfaceLanguage("en") {
            let lookedUp = Locked(initialState: 0), clickedAt = Locked<TimeInterval?>(initialState: nil)
            let r = InlineAnswerSessionTests().rig(
                wantedOnly: true,
                services: {
                    $0.accountMail = {
                        lookedUp.withLock { $0 += 1 }
                        return "li@example.com"
                    }
                    $0.clipboardHistory = ClipboardHistoryServices(
                        state: { .recording },
                        items: {
                            lookedUp.withLock { $0 += 1 }
                            return [ClipboardHistoryItem(text: "https://example.com/a", copiedAt: Platform.current.clock.now)]
                        })
                })
            let clock = r.clock
            r.host.session.services.buttonUsedWithin = { seconds in clickedAt.withLock { $0 }.map { clock.now - $0 <= seconds } ?? false }
            r.host.document = there + "\nHello "
            r.host.caretOffset = r.host.document.utf16.count
            r.host.focus()
            r.host.type(move.typed)
            clock.advance(0.1)
            if move.clicks { clickedAt.withLock { $0 = clock.now } }
            r.host.caretOffset = there.utf16.count
            for _ in 0..<(move.comes ? 1 : 5) { r.pauseEnds() }
            r.host.settle(timeout: 0.3) { false }
            #expect((lookedUp.withLock { $0 } > 0) == move.comes, "looked up")
            #expect((r.host.ghost?.contains("example") == true) == move.comes, "\(r.host.ghost ?? "nothing")")
        }
    }

    struct Following: CustomTestStringConvertible {
        var text: String, wantedOnly: Bool, usedUp: Bool
        var testDescription: String { "\(text.debugDescription), wanted only: \(wantedOnly), used up: \(usedUp)" }

        static let all = ["", "\nnext line", " and more", "."].flatMap { text in
            [(false, false), (true, false), (true, true)].map { Following(text: text, wantedOnly: $0, usedUp: $1) }
        }
    }

    @Test(arguments: ["my email is", "link:", "300 USD"], Following.all)
    func whatIsTypedBeforeOtherTextLooksUpNothing(typed: String, following: Following) async {
        await withInterfaceLanguage("en") {
            let lookedUp = Locked(initialState: 0)
            let looks: @Sendable () -> Void = { lookedUp.withLock { $0 += 1 } }
            let r = InlineAnswerSessionTests().rig(wantedOnly: following.wantedOnly, services: {
                $0.accountMail = {
                    looks()
                    return nil
                }
                $0.clipboardHistory = ClipboardHistoryServices(state: { .recording }, items: {
                    looks()
                    return []
                })
                $0.currencyRates = CurrencyRatesStore(file: nil) {
                    looks()
                    return InlineAnswerMoreKindsTests.rates
                }
            })
            if following.usedUp { r.store.cloudFailed(ProviderError.quotaExhausted, uptime: r.clock.now) }
            r.host.document = following.text
            r.host.caretOffset = 0
            r.host.focus()
            r.host.type(typed)
            r.pauseEnds()
            let isLast = following.text.isEmpty || following.text.hasPrefix("\n")
            #expect(r.host.settle(timeout: isLast ? 10 : 0.3) { lookedUp.withLock { $0 } > 0 } == isLast)
        }
    }

    @Test func anEmailFoundWhileTheKeyIsHandledComesUpToo() async {
        await withInterfaceLanguage("en") {
            let mail = Locked<String?>(initialState: nil)
            let r = InlineAnswerMoreKindsTests.rig { $0.accountMail = { mail.withLock { $0 } } }
            r.start()
            r.host.type("my email is")
            #expect(r.host.ghost == nil)
            mail.withLock { $0 = "li@example.com" }
            r.host.session.inlineAnswerLooksUp(after: "s", seen: nil)
            #expect(r.host.settle(timeout: 10) { r.host.ghost == " li@example.com" })
        }
    }

    @Test func noEmailOnceTheServiceSaysSignedOut() async {
        await withInterfaceLanguage("en") {
            let asked = Locked(initialState: 0)
            let r = InlineAnswerMoreKindsTests.rig {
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

    @Test func theLastAccountsEmailIsNotPutInAfterASwitch() async {
        await withInterfaceLanguage("en") {
            let mail = Locked(initialState: "alice@example.com")
            let r = InlineAnswerMoreKindsTests.rig { $0.accountMail = { mail.withLock { $0 } } }
            r.start()
            r.host.type("my email is")
            #expect(r.host.ghost == " alice@example.com")
            mail.withLock { $0 = "lice@example.com" }
            r.clock.advance(0.2)
            #expect(!r.host.press(InlineAnswerSessionTests.tab) && r.host.ghost == nil && r.host.document == "my email is")
        }
    }

    @Test(arguments: personal + [("300 USD", " (≈ ¥2,100)")], [true, false])
    func onesTypedWhereTheFieldIsReadOnlyLaterComeUpToo(_ asked: (String, String), routeComesFirst: Bool) async {
        await withInterfaceLanguage("en") {
            let r = InlineAnswerSessionTests().rig(wantedOnly: true, services: {
                $0.accountMail = { "li@example.com" }
                $0.clipboardHistory = ClipboardHistoryServices(
                    state: { .recording }, items: { [ClipboardHistoryItem(text: "https://example.com/a", copiedAt: Platform.current.clock.now)] })
                $0.currencyRates = CurrencyRatesStore(file: nil) { InlineAnswerMoreKindsTests.rates }
            })
            r.start()
            r.host.session.autocomplete.fastRoute = nil
            r.host.type(asked.0)
            let known = { InlineAnswerMoreKindsTests.update(.routed(.cloud(.hosted), lookup: r.host.session.autocomplete.routeLookup), to: r.host) }
            if routeComesFirst { known() }
            r.pauseEnds()
            if !routeComesFirst { known() }
            #expect(r.host.settle(timeout: 10) { r.host.ghost == asked.1 }, "\(r.host.ghost ?? "nothing")")
        }
    }

    static let spaced = [
        ("my email is", "li@example.com"), ("My email address is", "li@example.com"), ("我的邮箱是", "li@example.com"), ("link:", "https://example.com/a"),
        ("链接：", "https://example.com/a"),
    ]

    @Test(arguments: spaced, [" ", "\u{A0}"]) func aSpaceTypedAfterTheWordsStillGetsTheAnswer(_ asked: (String, String), space: String) async {
        await withInterfaceLanguage("en") {
            let r = Self.rigWithBoth()
            r.start()
            r.host.type(asked.0 + space)
            #expect(r.host.ghost == asked.1)
            r.take()
            #expect(r.host.document == asked.0 + space + asked.1)
            r.start()
            r.host.type(asked.0 + space)
            #expect(r.host.press(InlineAnswerSessionTests.escape) && r.host.ghost == nil)
            for again in [asked.0, asked.0 + space] {
                r.start()
                r.host.type(again)
                #expect(r.host.ghost == nil, "\(again): turned down once")
            }
        }
    }

    @Test(arguments: spaced + [("3+5=", "8"), ("we walked 5 miles", "(8 km)")], [true, false]) func aSpaceTypedWhileTheAnswerIsUpIsNotANo(_ asked: (String, String), toldLate: Bool) async throws {
        try await withInterfaceLanguage("en") {
            let r = Self.rigWithBoth()
            r.start()
            r.host.type(asked.0)
            let kind = try #require(r.host.session.autocomplete.suggestion?.answer)
            r.clock.advance(1)
            var context = r.host.context(wantedFor: FakeHost.space)
            if toldLate { context.text = context.text.map { FieldText(before: String($0.before.dropLast()), after: $0.after) } }
            r.host.press(FakeHost.space, with: context)
            #expect(r.store.learning.answersNotTaken(kind, in: "com.example.editor") == 0)
            if r.host.ghost == nil { r.pauseEnds() }
            #expect(r.host.ghost == asked.1)
            r.clock.advance(0.05)
            #expect(r.host.press(InlineAnswerSessionTests.tab) && r.host.document == asked.0 + " " + asked.1, "Tab right after the space")
        }
    }

    @Test(arguments: ["my email is  ", "我的邮箱 ", "what my email is ", "my email is a", "没有链接： ", "link:\n"])
    func nothingElseAfterTheWordsGetsIt(typed: String) async {
        await withInterfaceLanguage("en") {
            let r = Self.rigWithBoth()
            r.start()
            r.host.type(typed)
            #expect(r.host.ghost == nil)
        }
    }

    @Test(arguments: [("my emai", "l is"), ("lin", "k:"), ("my email i", "s ")])
    func typedThroughASuggestionTheyLookUpNothingBeforeTheFieldIsRead(_ typed: (first: String, rest: String)) async {
        await withInterfaceLanguage("en") {
            let lookedUp = Locked(initialState: 0)
            let looks: @Sendable () -> Void = { lookedUp.withLock { $0 += 1 } }
            let r = InlineAnswerSessionTests().rig(wantedOnly: true, suggests: typed.rest + " here", services: {
                $0.accountMail = {
                    looks()
                    return nil
                }
                $0.clipboardHistory = ClipboardHistoryServices(state: { .recording }, items: {
                    looks()
                    return []
                })
            })
            r.start()
            r.host.type(typed.first)
            r.pauseEnds()
            #expect(r.host.ghost == typed.rest + " here")
            r.clock.advance(4)
            for character in typed.rest {
                let key = character == " " ? FakeHost.space : KeyEvent(keyCode: 0, characters: String(character))
                var context = r.host.context(wantedFor: key)
                context.text = nil
                r.host.press(key, with: context)
            }
            #expect(r.host.document == typed.first + typed.rest && lookedUp.withLock { $0 } == 0)
            r.pauseEnds()
            #expect(r.host.ghost == " here", "nothing to put in: the suggestion stays")
        }
    }

    @Test(arguments: [("我的邮箱", true), ("我的邮箱 ", false), ("我的邮箱是 ", true), ("my email is ", true), ("my email is\t", false)])
    func wordsAreAskedAboutOnlyWhereAnAnswerCanCome(typed: String, asks: Bool) {
        let setting = InlineAnswer.Setting(
            now: Date(timeIntervalSince1970: 0), timeZone: .gmt, region: "US", interfaceLanguage: "en", writesChinese: true)
        #expect(InlineAnswer.asks(for: InlineAnswer.mail, before: typed, in: setting) == asks)
    }

    enum Gone: CaseIterable { case cleared, stopped, old, fromTheFuture, nothing }

    @Test(arguments: Gone.allCases) func aLinkNoLongerInTheHistoryIsNotPutIn(gone: Gone) async {
        await withInterfaceLanguage("en") {
            let (link, copiedAt) = ("https://example.com/a", Platform.current.clock.now)
            let state = Locked<Gone?>(initialState: nil)
            let r = InlineAnswerMoreKindsTests.rig {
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

    @Test(arguments: [true, false]) func anEmailAlreadyUpIsNotPutInAfterASignOut(serviceSays: Bool) async {
        await withInterfaceLanguage("en") {
            let mail = Locked<String?>(initialState: "li@example.com")
            let r = InlineAnswerMoreKindsTests.rig { $0.accountMail = { mail.withLock { $0 } } }
            r.start()
            r.host.type("my email is")
            #expect(r.host.ghost == " li@example.com")
            if serviceSays {
                InlineAnswerMoreKindsTests.update(.answered(.failure(ProviderError.signedOut), request: 0), to: r.host)
                #expect(r.host.ghost == nil)
            } else {
                mail.withLock { $0 = nil }
            }
            r.clock.advance(0.2)
            #expect(!r.host.press(InlineAnswerSessionTests.tab), "Tab is the app's")
            #expect(r.host.ghost == nil && r.host.document == "my email is")
        }
    }
}

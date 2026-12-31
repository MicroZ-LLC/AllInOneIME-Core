import Foundation
import Testing

@testable import AllInOneIMECore
@testable import AllInOneIMETestSupport

@Suite struct InlineAnswerLateTextTests {
    struct App: Sendable, CustomTestStringConvertible {
        var toldLate: Int, readLate: Int, corrects: Bool
        var testDescription: String { "told \(toldLate) late, read \(readLate) late\(corrects ? ", corrects what is typed" : "")" }

        static let all = [false, true].flatMap { corrects in
            [(0, 0), (0, 1), (1, 0), (1, 1), (1, 2), (2, 2), (2, 3)].map { App(toldLate: $0, readLate: $1, corrects: corrects) }
        }

        func shown(_ states: [String], late: Int) -> FieldText {
            let text = states[max(0, states.count - 1 - late)]
            guard corrects else { return FieldText(before: text, after: "") }
            let corrected = text.replacingOccurrences(of: "\"", with: "“").replacingOccurrences(of: "--", with: "—")
                .replacingOccurrences(of: "my email", with: "My email").replacingOccurrences(of: "link:", with: "Link:")
                .replacingOccurrences(of: "...", with: "…").replacingOccurrences(of: "adn", with: "and").replacingOccurrences(of: " iz ", with: " is ")
            return FieldText(before: corrected, after: "")
        }
    }

    static func rig(suggests: String = " and more.") -> InlineAnswerSessionTests.Rig {
        InlineAnswerSessionTests().rig(wantedOnly: true, suggests: suggests, services: {
            $0.accountMail = { "li@example.com" }
            $0.clipboardHistory = ClipboardHistoryServices(
                state: { .recording }, items: { [ClipboardHistoryItem(text: "https://example.com/a", copiedAt: Platform.current.clock.now)] })
        })
    }

    static func press(_ keys: [KeyEvent], _ r: InlineAnswerSessionTests.Rig, _ app: App, _ states: Locked<[String]>) {
        for key in keys {
            var context = r.host.context(wantedFor: key)
            if context.read.contains(.text) { context.text = app.shown(states.withLock { $0 }, late: app.toldLate) }
            if let text = key.printableText { states.withLock { $0.append($0[$0.count - 1] + text) } }
            r.host.press(key, with: context)
        }
    }

    static func typed(_ text: String, after before: String = "", in app: App, catchesUp: Bool = true, rig r: InlineAnswerSessionTests.Rig = rig()) -> InlineAnswerSessionTests.Rig {
        let states = Locked(initialState: [before]), readsSince = Locked<Int?>(initialState: nil)
        r.start(before)
        r.host.reading = FakeHost.FieldReads(
            context: { [unowned host = r.host] in
                var context = host.context
                let caughtUp = readsSince.withLock { reads in
                    defer { reads? += 1 }
                    return catchesUp && (reads ?? 0) > 0
                }
                context.text = app.shown(states.withLock { $0 }, late: caughtUp ? 0 : app.readLate)
                return context
            }, text: { _ in nil })
        press(text.map { $0 == " " ? FakeHost.space : KeyEvent(keyCode: 0, characters: String($0)) }, r, app, states)
        r.clock.advance(0.7)
        readsSince.withLock { $0 = 0 }
        for _ in 0..<4 where r.host.ghost == nil { r.pauseEnds() }
        r.clock.advance(0.2)
        let hasCaughtUp = app.readLate == 0 || catchesUp && readsSince.withLock { $0 ?? 0 } > 1
        press([InlineAnswerSessionTests.tab], r, hasCaughtUp ? App(toldLate: 0, readLate: 0, corrects: app.corrects) : app, states)
        return r
    }

    static let asked = [
        ("my email is", " li@example.com"), ("my email is ", "li@example.com"), ("hi, my email is ", "li@example.com"), ("link:", " https://example.com/a"),
        ("she said \"my email is ", "li@example.com"), ("so -- my email is ", "li@example.com"), ("link: ", "https://example.com/a"), ("我的邮箱是 ", "li@example.com"), ("we walked 5 miles", " (8 km)"),
        ("1+1000000=", "1000001"), ("1+2=", "3"), ("2+1111111=", "1111113"),
    ]

    @Test(arguments: asked, App.all) func tabPutsInOneSpaceHoweverLateTheAppTellsItsText(_ asked: (String, String), app: App) async {
        await withInterfaceLanguage("en") { #expect(Self.typed(asked.0, in: app).host.document == asked.0 + asked.1) }
    }

    @Test(arguments: [0, 1, 2], [false, true]) func aPauseWhoseTextWasLateDoesNotKeepTheAnswerAway(late: Int, corrects: Bool) async {
        await withInterfaceLanguage("en") {
            let r = Self.rig(suggests: "s here"), app = App(toldLate: 0, readLate: late, corrects: corrects), typed = Locked(initialState: [""])
            r.start()
            r.host.reading = FakeHost.FieldReads(
                context: { [unowned host = r.host] in
                    var context = host.context
                    context.text = app.shown(typed.withLock { $0 }, late: app.readLate)
                    return context
                }, text: { _ in nil })
            let keys = "my email is".map { $0 == " " ? FakeHost.space : KeyEvent(keyCode: 0, characters: String($0)) }
            Self.press(keys.dropLast(), r, app, typed)
            r.pauseEnds()
            #expect(r.host.ghost == "s here")
            var context = r.host.context(wantedFor: keys[keys.count - 1])
            context.text = nil
            typed.withLock { $0.append("my email is") }
            r.host.press(keys[keys.count - 1], with: context)
            if r.host.ghost != " li@example.com" { r.pauseEnds() }
            #expect(r.host.ghost == " li@example.com")
        }
    }

    @Test(arguments: App.all) func theMailDoesNotComeOnceTheSentenceGoesOn(app: App) async {
        await withInterfaceLanguage("en") {
            let document = Self.typed("my email is a ", in: app).host.document
            #expect(!document.contains("@"), "\(document)")
        }
    }

    static let spaced = [
        ("we walked 5 miles ", "(8 km)"), ("5英里 ", "（8 公里）"), ("15% of 230 ", "= 34.5"), ("3+5= ", "8"),
        ("480 split 3 ways ", "= 160 each"), ("9am to 5pm ", "(8 h)"), ("1+2= ", "3"),
    ]

    @Test(arguments: spaced, App.all) func aSpaceAfterItKeepsTheAnswerAndNoOtherIsAdded(_ asked: (String, String), app: App) async {
        await withInterfaceLanguage("en") { #expect(Self.typed(asked.0, in: app).host.document == asked.0 + asked.1) }
    }

    static let more = App.all + [App(toldLate: 3, readLate: 4, corrects: false), App(toldLate: 4, readLate: 5, corrects: false), App(toldLate: 5, readLate: 6, corrects: false)]

    static let afterOther = [
        ("total ", "1+2=", "3"), ("2", "2+2=", "24"), ("1+", "1+2=", "4"), ("1", "11+1=", "112"), ("", "1+1=", "2"), ("", "5 miles", " (8 km)"),
        ("", "1+1234512345=", "1234512346"), ("1+", "1234512345=", "1234512346"), ("5+1", "1=", "16"), ("15% of 23", "3", " = 34.95"),
        ("15% of 23", "000000", " = 3450000"),
    ]

    @Test(arguments: afterOther, more)
    func aSumTypedAfterOtherTextIsRightOrDoesNotCome(_ typed: (String, String, String), app: App) async {
        await withInterfaceLanguage("en") {
            let document = Self.typed(typed.1, after: typed.0, in: app).host.document
            #expect(document == typed.0 + typed.1 + typed.2)
        }
    }

    static let whole = [
        ("3+5=", "8"), ("1+1=", "2"), ("23*17=", "391"), ("my email is", " li@example.com"), ("link:", " https://example.com/a"),
        ("15% of 230", " = 34.5"), ("5 miles", " (8 km)"), ("9am to 5pm", " (8 h)"), ("3+5= ", "8"), ("my email is ", "li@example.com"),
    ]

    @Test(arguments: whole, more) func whereverTheTypingStartsTheAnswerComes(_ asked: (String, String), app: App) async {
        await withInterfaceLanguage("en") {
            for there in 0..<asked.0.count {
                let document = Self.typed(String(asked.0.dropFirst(there)), after: String(asked.0.prefix(there)), in: app).host.document
                #expect(document == asked.0 + asked.1, "typed after \(asked.0.prefix(there).debugDescription)")
            }
        }
    }

    @Test(arguments: [3, 4]) func aKeyAfterAPauseWithLateTextIsNotAnsweredFromIt(late: Int) async {
        await withInterfaceLanguage("en") {
            let r = Self.rig(), keys = "1+2=".map { KeyEvent(keyCode: 0, characters: String($0)) }
            r.start("3+")
            r.host.reading = FakeHost.FieldReads(
                context: { [unowned host = r.host] in
                    var context = host.context
                    context.text = FieldText(before: String(host.document.dropLast(late)), after: "")
                    return context
                }, text: { _ in nil })
            keys.dropLast().forEach { r.host.press($0, with: r.host.context(wantedFor: $0)) }
            r.pauseEnds()
            var context = r.host.context(wantedFor: keys[3])
            context.text = nil
            r.host.press(keys[3], with: context)
            #expect(r.host.document == "3+1+2=" && (r.host.ghost ?? "6") == "6", "\(r.host.ghost ?? "nothing")")
        }
    }

    @Test(arguments: [("", "15% of 23000000"), ("15% of ", "23000000"), ("", "15% of 2300000 ")])
    func anAppThatNeverCatchesUpGetsNoAnswerRatherThanAWrongOne(_ typed: (String, String)) async {
        await withInterfaceLanguage("en") {
            let r = Self.typed(typed.1, after: typed.0, in: App(toldLate: 4, readLate: 5, corrects: false), catchesUp: false)
            let whole = typed.0 + typed.1, right = typed.1.hasSuffix(" ") ? "= 345000" : " = 3450000"
            #expect([whole, whole + "\t", whole + " and more.", whole + right].contains(r.host.document), "\(r.host.document)")
        }
    }

    @Test(arguments: ["", "total ", "1+", "2", "5+1", "3+5=", "15% of ", "15% of 23", "15% of 1000", "we walked ", "9am to 1", "11", "ran 3 miles"], more.filter { [0, 3, 5, 6].contains($0.readLate) && !$0.corrects })
    func whateverIsTypedAfterOtherTextAWrongAnswerNeverComes(_ before: String, app: App) async {
        let now = Date(timeIntervalSince1970: 1_766_448_000), utc = TimeZone(secondsFromGMT: 0) ?? .current
        let setting = InlineAnswer.Setting(now: now, timeZone: utc, region: "US", interfaceLanguage: "en", writesChinese: false)
        await withInterfaceLanguage("en") {
            for typed in [
                "1+2=", "2+2=", "11+1=", "1=", "3", "000", "000000", "ab", " or", "5 miles", "15% of 230", "15% of 23000000", "1+1234512345=", "=", "s",
                "1234512345=", "9am to 11am", "1am", "and 5 miles or so ", "3+5=8 and ",
            ] {
                let document = Self.typed(typed, after: before, in: app).host.document, whole = before + typed
                let right = InlineAnswer.found(before: whole, after: "", in: setting)?.answer.text
                let rest = String(document.dropFirst(whole.count))
                #expect(document.hasPrefix(whole) && ["", "\t", " and more.", "and more.", right].contains(rest), "\(document)")
            }
        }
    }

    @Test(arguments: [("link", "abc:"), ("so link", "and then more:"), ("my email", "s is "), ("my email", "s that went out is ")], [1, 2, 4, 5, 12])
    func textOnlyGuessedAtLooksNothingPersonalUp(_ text: (there: String, typed: String), late: Int) async {
        await withInterfaceLanguage("en") {
            let lookedUp = Locked(initialState: 0), looks: @Sendable () -> Void = { lookedUp.withLock { $0 += 1 } }
            let rig = InlineAnswerSessionTests().rig(wantedOnly: true, suggests: " and more.", services: {
                $0.accountMail = {
                    looks()
                    return "li@example.com"
                }
                $0.clipboardHistory = ClipboardHistoryServices(state: { .recording }, items: {
                    looks()
                    return []
                })
            })
            for catchesUp in [true, false] {
                let app = App(toldLate: late, readLate: late, corrects: false)
                _ = Self.typed(text.typed, after: text.there, in: app, catchesUp: catchesUp, rig: rig)
            }
            #expect(lookedUp.withLock { $0 } == 0)
        }
    }

    @Test func aSumLeftToTheSystemTakesTheSuggestionTypedThroughDown() async {
        await withInterfaceLanguage("en") {
            let r = InlineAnswerSessionTests().rig(wantedOnly: true, suggests: "5=8 and more", services: { $0.systemAnswersSums = { _ in true } })
            r.start("so 3")
            r.host.type("+")
            r.pauseEnds()
            #expect(r.host.ghost == "5=8 and more")
            r.clock.advance(4)
            for character in "5=" {
                let key = KeyEvent(keyCode: 0, characters: String(character))
                var context = r.host.context(wantedFor: key)
                context.text = nil
                r.host.press(key, with: context)
            }
            r.pauseEnds()
            #expect(r.host.document == "so 3+5=" && r.host.ghost == nil, "\(r.host.ghost ?? "nothing")")
        }
    }

    static let correcting = App.all.filter(\.corrects) + [(3, 4), (4, 4)].map { App(toldLate: $0, readLate: $1, corrects: true) }

    @Test(arguments: ["total--3+5=", "total--3+5= ", "so--12*3=", "total amount--3+5=", "the total is...3+5=", "the total adn 3+5="], correcting)
    func aShortSumRightAfterCorrectedTextIsAnswered(typed: String, app: App) async {
        await withInterfaceLanguage("en") {
            let document = Self.typed(typed, in: app).host.document
            #expect(document == typed + (typed.contains("*") ? "36" : "8"), "\(document)")
        }
    }

    @Test(arguments: ["total--3+5=8 and", "so--5 miles or", "total--3+5=8 or more"], [3, 5, 8])
    func anAnswerThatWasTypedOverDoesNotComeFromACorrectedLateText(typed: String, late: Int) async {
        await withInterfaceLanguage("en") {
            let document = Self.typed(typed, in: App(toldLate: late, readLate: late, corrects: true)).host.document
            #expect(document.hasPrefix(typed) && !document.dropFirst(typed.count).contains { $0.isNumber }, "\(document)")
        }
    }

    @Test(arguments: ["total--3+5=", "total 3+5=", "plain words here"], [0, 2, 3])
    func nothingOfTheFieldIsKeptOnceItIsLeft(typed: String, late: Int) async {
        await withInterfaceLanguage("en") {
            let r = Self.rig(), app = App(toldLate: late, readLate: late, corrects: true), states = Locked(initialState: ["wombat "])
            r.start("wombat ")
            r.host.reading = FakeHost.FieldReads(
                context: { [unowned host = r.host] in
                    var context = host.context
                    context.text = app.shown(states.withLock { $0 }, late: late)
                    return context
                }, text: { _ in nil })
            Self.press(typed.map { $0 == " " ? FakeHost.space : KeyEvent(keyCode: 0, characters: String($0)) }, r, app, states)
            r.pauseEnds()
            r.host.session.autocompleteLeft(.unseen)
            let field = r.host.session.autocomplete
            for (name, value) in Mirror(reflecting: field).children where !["told", "request"].contains(name) {
                #expect(!String(reflecting: value).contains("wombat"), "\(name ?? "")")
            }
        }
    }

    static let overlaps = [
        ("15% of 12", "121"), ("15% of 12", "12"), ("15% of 1", "2312"), ("15% of 12345", "12345"), ("15% of 1234512", "3451234512"),
        ("we walked 5", "55 miles"), ("300 USD 300", " USD 300 USD"), ("12345", "12345 miles"), ("123456", "123456 miles"), ("so 9am to 1", "11am"),
    ]

    @Test(arguments: overlaps, [1, 2, 3, 4, 5, 6, 9, 10, 11])
    func keysThatAlsoEndTheTextBeforeAreNotTakenForTheNewOnes(_ text: (there: String, typed: String), late: Int) async {
        let now = Date(timeIntervalSince1970: 1_766_448_000), utc = TimeZone(secondsFromGMT: 0) ?? .current
        let setting = InlineAnswer.Setting(now: now, timeZone: utc, region: "US", interfaceLanguage: "en", writesChinese: false)
        await withInterfaceLanguage("en") {
            let app = App(toldLate: late, readLate: late, corrects: false), whole = text.there + text.typed
            let document = Self.typed(text.typed, after: text.there, in: app).host.document
            let right = InlineAnswer.found(before: whole, after: "", in: setting)?.answer.text
            #expect(["", "\t", " and more.", "and more.", right].contains(String(document.dropFirst(whole.count))), "\(document)")
        }
    }

    static let again = [
        (there: "1+", typed: "1+1=", late: 2, right: Optional("3")), ("91+2", "1+2=", 3, "114"), ("so 5 miles", "5 miles", 6, nil), ("link", "link:", 4, nil),
        ("my email is", "my email is", 10, nil), ("we walked 5", "5 miles", 6, " (88.5 km)"),
    ]

    @Test(arguments: again) func whatIsTypedOnceMoreIsReadAgainAtTab(_ text: (there: String, typed: String, late: Int, right: String?)) async {
        await withInterfaceLanguage("en") {
            let r = Self.rig(), states = Locked(initialState: [text.there]), whole = text.there + text.typed
            let late = App(toldLate: text.late, readLate: text.late, corrects: false), caughtUp = App(toldLate: 0, readLate: 0, corrects: false)
            r.start(text.there)
            Self.press(text.typed.map { $0 == " " ? FakeHost.space : KeyEvent(keyCode: 0, characters: String($0)) }, r, late, states)
            r.clock.advance(1)
            Self.press([InlineAnswerSessionTests.tab], r, caughtUp, states)
            guard let right = text.right else { return #expect([whole, whole + "\t"].contains(r.host.document), "\(r.host.document)") }
            guard r.host.ghost != nil else { return #expect([whole + right, whole + "\t"].contains(r.host.document), "\(r.host.document)") }
            #expect(r.host.document == whole && r.host.ghost == right, "\(r.host.document)")
            r.clock.advance(1)
            Self.press([InlineAnswerSessionTests.tab], r, caughtUp, states)
            #expect(r.host.document == whole + right)
        }
    }

    @Test(arguments: again) func anAppOnlyHalfCaughtUpAtTabGetsNoWrongAnswer(_ text: (there: String, typed: String, late: Int, right: String?)) async {
        await withInterfaceLanguage("en") {
            for less in 1..<text.late {
                let late = App(toldLate: text.late, readLate: text.late, corrects: false), whole = text.there + text.typed
                let r = Self.rig(), states = Locked(initialState: [text.there])
                r.start(text.there)
                Self.press(text.typed.map { $0 == " " ? FakeHost.space : KeyEvent(keyCode: 0, characters: String($0)) }, r, late, states)
                r.clock.advance(1)
                Self.press([InlineAnswerSessionTests.tab], r, App(toldLate: less, readLate: less, corrects: false), states)
                let right = [whole, whole + "\t", whole + (text.right ?? "")]
                #expect(right.contains(r.host.document), "\(less) late: \(r.host.document)")
            }
        }
    }

    static let changed = [
        ("3+5=", "3+6="), ("3+5=", ""), ("3+5=", "3+5=8"), ("3+5=", "see you"), ("3+5=", "3+"), ("my email is", "my"), ("my email is ", "my em"),
        ("link:", "lin"), ("15% of 230", "15% of 2"), ("5 miles", "5"),
    ]

    @Test(arguments: changed) func anAnswerIsNotPutAfterTextTheAppChangedSince(typed: String, now: String) async {
        await withInterfaceLanguage("en") {
            let r = Self.rig()
            r.start()
            r.host.type(typed)
            for _ in 0..<4 where r.host.ghost == nil { r.pauseEnds() }
            #expect(r.host.ghost != nil)
            r.host.document = now
            for _ in 0..<2 {
                r.clock.advance(1)
                r.host.press(InlineAnswerSessionTests.tab)
                r.pauseEnds()
            }
            let right = now == "15% of 2" ? " = 0.3" : ""
            #expect(["", "\t", "\t\t", right].contains(String(r.host.document.dropFirst(now.count))), "\(r.host.document)")
        }
    }

    @Test(arguments: ["3+6=", "3+5=8", "3+"], [false, true]) func aTabThatIsTheAppsStaysSoAfterTheTextChanged(now: String, isShifted: Bool) async {
        await withInterfaceLanguage("en") {
            let r = Self.rig(), tab = InlineAnswerSessionTests.tab
            r.start()
            r.host.type("3+5=")
            #expect(r.host.ghost == "8")
            r.clock.advance(isShifted ? 1 : 0.05)
            var context = r.host.context(wantedFor: tab)
            context.read.formUnion([.text, .selectedRange])
            context.text = FieldText(before: now, after: "")
            let key = KeyEvent(keyCode: tab.keyCode, characters: "\t", modifiers: isShifted ? .shift : [])
            #expect(!r.host.press(key, with: context) && r.host.ghost == nil)
        }
    }

    @Test(arguments: ["link:", "my email is ", "3+5=link:"]) func takingASumLooksNothingPersonalUp(now: String) async {
        await withInterfaceLanguage("en") {
            let lookedUp = Locked(initialState: 0), looks: @Sendable () -> Void = { lookedUp.withLock { $0 += 1 } }
            let r = InlineAnswerSessionTests().rig(services: {
                $0.accountMail = {
                    looks()
                    return "li@example.com"
                }
                $0.clipboardHistory = ClipboardHistoryServices(state: { .recording }, items: {
                    looks()
                    return []
                })
            })
            r.start()
            r.host.type("3+5=")
            #expect(r.host.ghost == "8")
            r.clock.advance(1)
            r.host.document = now
            r.host.press(InlineAnswerSessionTests.tab)
            #expect(lookedUp.withLock { $0 } == 0 && !r.host.document.contains("8"), "\(r.host.document)")
        }
    }

    @Test func aSpaceTheAppAddedIsNotFollowedByAnother() async {
        await withInterfaceLanguage("en") {
            let r = Self.rig()
            r.start()
            r.host.type("my email is")
            for _ in 0..<4 where r.host.ghost == nil { r.pauseEnds() }
            #expect(r.host.ghost == " li@example.com")
            r.host.document = "my email is "
            for _ in 0..<2 {
                r.clock.advance(1)
                r.host.press(InlineAnswerSessionTests.tab)
            }
            #expect(["my email is ", "my email is li@example.com"].contains(r.host.document), "\(r.host.document)")
        }
    }

    @Test func anAnswerIsNotPutOverTextSelectedSince() async {
        await withInterfaceLanguage("en") {
            let r = Self.rig()
            r.start()
            r.host.type("3+5=")
            #expect(r.host.ghost == "8")
            r.clock.advance(1)
            var context = r.host.context(wantedFor: InlineAnswerSessionTests.tab)
            context.selectedRange = 0..<3
            #expect(!r.host.press(InlineAnswerSessionTests.tab, with: context))
            #expect(r.host.ghost == nil && !r.host.document.contains("8"))
        }
    }

    @Test(arguments: ["my email iz ", "Hi, my email iz ", "adn my email iz "], [0, 1, 2])
    func aWordCorrectedAtTheSpaceStillGetsTheAnswer(typed: String, toldLate: Int) async {
        await withInterfaceLanguage("en") {
            let r = Self.typed(typed, in: App(toldLate: toldLate, readLate: 0, corrects: true))
            #expect(r.host.document == typed + "li@example.com")
        }
    }

    @Test(arguments: ["Hi, my email iz a", "Hi, my email iz an", "Hi, my email iz and"], [1, 2, 3])
    func aCorrectedWordTheAppStopsAtIsNotAnsweredOnceTheTypingWentOn(typed: String, late: Int) async {
        await withInterfaceLanguage("en") {
            for catchesUp in [true, false] {
                let r = Self.typed(typed, in: App(toldLate: late, readLate: late, corrects: true), catchesUp: catchesUp)
                let rest = String(r.host.document.dropFirst(typed.count))
                #expect(["", "\t", " and more.", "and more."].contains(rest), "\(r.host.document)")
            }
        }
    }

    @Test(arguments: [("my email is ", "a"), ("my email is ", "ab"), ("3+5=", "a"), ("we walked 5 miles", " or")], [false, true])
    func anAnswerOfTheTextBeforeDoesNotComeWhenTheNewKeysAreNotTold(_ typed: (String, String), catchesUp: Bool) async {
        await withInterfaceLanguage("en") {
            let r = Self.typed(typed.1, after: typed.0, in: App(toldLate: 3, readLate: 3, corrects: false), catchesUp: catchesUp)
            #expect(r.host.document.hasPrefix(typed.0 + typed.1))
            #expect(!r.host.document.contains("@") && !r.host.document.contains("8"), "\(r.host.document)")
        }
    }

    @Test(arguments: more) func aLongNumberTheAppIsBehindWithIsNotAnsweredAsAShortOne(app: App) async {
        await withInterfaceLanguage("en") {
            #expect(Self.typed("15% of 23000000", in: app).host.document == "15% of 23000000 = 3450000")
            #expect(Self.typed("23000000", after: "15% of ", in: app).host.document == "15% of 23000000 = 3450000")
        }
    }
}

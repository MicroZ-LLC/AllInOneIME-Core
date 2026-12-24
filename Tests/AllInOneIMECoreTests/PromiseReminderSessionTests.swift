import Foundation
import Testing
@testable import AllInOneIMECore
import AllInOneIMETestSupport

@Suite(.serialized)
struct PromiseReminderSessionTests {
    static let sentence = "I'll send you the quote tomorrow at 3pm"
    static let app = "com.example.editor"
    typealias Keys = InlineAnswerSessionTests

    final class Added: Sendable {
        let drafts = Locked<[ReminderDraft]>(initialState: [])
        let fails: Bool
        init(fails: Bool) { self.fails = fails }
        var titles: [String] { drafts.withLock { $0.map(\.title) } }
    }

    struct Refused: LocalizedError { var errorDescription: String? { "Reminders is off for this app" } }

    struct Rig {
        var host: FakeHost
        var model: CloudModel
        var clock: Uptime
        var store: AutocompleteStore
        var added: Added

        func pauseEnds() {
            clock.advance(1)
            host.fireTimers { if case .autocomplete = $0 { true } else { false } }
        }

        func write(_ text: String) {
            host.type(text)
            pauseEnds()
        }

        func take() -> Bool {
            clock.advance(0.2)
            return host.press(Keys.tab)
        }

        var offers: [String] { host.outputs.compactMap { if case let .offer(offer?) = $0 { offer.text } else { nil } } }
        var notices: [String] { host.outputs.compactMap { if case let .notice(text) = $0 { text } else { nil } } }
    }

    func rig(_ document: String = "", fails: Bool = false, wantedOnly: Bool = false, change: (inout Config) -> Void = { _ in }) -> Rig {
        var config = Config.default
        config.provider = .apple
        config.uiLanguage = "en"
        config.setOrder([Language.english])
        config.autocompleteOnHere()
        change(&config)
        let fixed = config, model = CloudModel { _ in " and more." }, clock = Uptime(), store = AutocompleteStore(), added = Added(fails: fails)
        var services = SessionServices(converter: model.converter { fixed }, loadSettings: { fixed })
        services.uptime = { clock.now }
        services.buttonUsedWithin = { _ in false }
        services.pointerUsedWithin = { _ in false }
        services.autocomplete = store
        services.parseReminder = { PromiseReminder079Session.parse($0) }
        services.addReminder = { draft in
            if added.fails { throw Refused() }
            added.drafts.withLock { $0.append(draft) }
        }
        let host = FakeHost(services: services)
        host.appTypesKeys = true
        host.readsWhatIsWanted = wantedOnly
        host.document = document
        host.waitsForTheCloud()
        host.focus()
        return Rig(host: host, model: model, clock: clock, store: store, added: added)
    }

    func inEnglish(_ body: () throws -> Void) async rethrows {
        try await withInterfaceLanguage("en") { try body() }
    }

    @Test(arguments: [false, true]) func itIsOfferedAfterThePauseWithNoRequest(wantedOnly: Bool) async {
        await inEnglish {
            let r = rig(wantedOnly: wantedOnly)
            r.host.type(Self.sentence)
            #expect(r.host.offer == nil)
            r.pauseEnds()
            r.pauseEnds()
            #expect(r.host.offer?.kind == .reminder && r.host.ghost == nil && r.model.requests.isEmpty)
            #expect(r.host.offer?.text.hasPrefix("Remind me: tomorrow ") == true && r.host.offer?.text.hasSuffix(" · send you the quote") == true)
            #expect(r.added.titles.isEmpty)
        }
    }

    @Test func thePauseIsSixTenthsOfASecond() async {
        await inEnglish {
            let r = rig()
            r.host.type(Self.sentence)
            let last = r.host.timers.last { if case .autocomplete = $0 { true } else { false } }
            #expect(last.flatMap { r.host.timerDelays[$0] } == 0.6)
        }
    }

    @Test(arguments: [false, true]) func closingPunctuationOffersAtOnce(wantedOnly: Bool) async {
        await inEnglish {
            let r = rig(wantedOnly: wantedOnly)
            r.host.type(Self.sentence + "!")
            #expect(r.host.offer != nil)
        }
    }

    @Test func tabAddsItOnceAndNeverChangesTheText() async {
        await inEnglish {
            let r = rig()
            r.write(Self.sentence)
            #expect(r.take() && r.host.offer == nil)
            r.host.settle(timeout: 5) { r.notices.contains { $0.hasPrefix("Reminder added: ") } }
            let notice = r.notices.last
            #expect(notice?.hasPrefix("Reminder added: tomorrow ") == true && notice?.hasSuffix("(in Reminders)") == true)
            let timer = r.host.timers.last { if case .notice = $0 { true } else { false } }
            #expect(timer.flatMap { r.host.timerDelays[$0] } == 2)
            #expect(r.host.document == Self.sentence && r.added.titles == ["send you the quote"])
            #expect(!r.host.press(Keys.undo), "Command-Z is the app's")
            #expect(!r.take() && r.added.titles.count == 1)
        }
    }

    @Test(arguments: [true, false]) func theSameSentenceIsNotOfferedAgain(byTab: Bool) async {
        await inEnglish {
            let r = rig()
            r.write(Self.sentence)
            if byTab { #expect(r.take()) } else { #expect(r.host.press(Keys.escape)) }
            #expect(r.host.offer == nil && r.host.document == Self.sentence)
            r.write(".")
            #expect(r.host.offer == nil)
            r.host.focus()
            r.write("\n" + Self.sentence)
            #expect(r.host.offer == nil && r.offers.count == 1)
            r.host.document = ""
            r.write("I'll call you tomorrow")
            #expect(r.host.offer != nil, "another promise")
        }
    }

    @Test func theNextKeyTakesItDownAndItComesBack() async {
        await inEnglish {
            let r = rig()
            r.write(Self.sentence)
            r.host.type(" with")
            #expect(r.host.offer == nil)
            r.write(" the terms")
            #expect(r.host.offer?.text.hasSuffix("send you the quote with the terms") == true)
            r.host.type(" ")
            #expect(r.store.learning.promisesNotTaken(in: Self.app) == 1, "the same sentence counts once")
        }
    }

    @Test func fiveNotTakenStopItInThatAppUntilTheSwitch() async {
        await inEnglish {
            let r = rig()
            for count in 1...5 {
                r.write("I'll send file \(count) tomorrow")
                #expect(r.host.offer != nil, "\(count)")
                r.host.type(" ")
                r.host.document = ""
            }
            r.write("I'll send file 6 tomorrow")
            #expect(r.host.offer == nil)
            r.store.switched(on: false)
            r.store.switched(on: true)
            r.host.document = ""
            r.write("I'll send file 7 tomorrow")
            #expect(r.host.offer != nil)
        }
    }

    @Test func aFailureSaysWhyAndLeavesTheTextAlone() async {
        await inEnglish {
            let r = rig(fails: true)
            r.write(Self.sentence)
            #expect(r.take())
            r.host.settle(timeout: 5) { r.notices.contains("Reminders is off for this app") }
            #expect(r.notices.last == "Reminders is off for this app")
            #expect(r.host.document == Self.sentence && r.host.copied.isEmpty && !r.host.session.composer.isComposing)
        }
    }

    @Test func noYesToTheCloudNeeded() async {
        await inEnglish {
            let r = rig { $0.cloudAutocompleteMac = nil }
            #expect(!r.host.session.autocompleteMayRun())
            r.write(Self.sentence)
            #expect(r.host.offer != nil)
            let part = rig("I'll send you the quote ", wantedOnly: true) { $0.cloudAutocompleteMac = nil }
            part.write("to check tomorrow")
            #expect(part.host.offer != nil, "the field's own text counts")
        }
    }

    @Test func offWhereAutocompleteIs() async {
        await inEnglish {
            let off = rig { $0.autocomplete = false }
            off.write(Self.sentence)
            #expect(off.host.offer == nil && off.offers.isEmpty)
            let terminal = rig()
            terminal.host.terminal = true
            terminal.host.focus()
            terminal.write(Self.sentence + ".")
            #expect(terminal.offers.isEmpty)
        }
    }

    @Test func noRoomIsUnseen() async {
        await inEnglish {
            let r = rig()
            r.write(Self.sentence)
            r.host.send(.ghostNotShown(r.host.offer?.text ?? ""))
            #expect(r.host.offer == nil && !r.take() && r.store.learning.promisesNotTaken(in: Self.app) == 0)
        }
    }

    @Test func anInlineAnswerGoesFirst() async {
        await inEnglish {
            let r = rig()
            r.write("I'll send it in 3 days")
            #expect(r.host.ghost != nil && r.offers.isEmpty)
        }
    }

    @Test func whatIsLearnedHoldsNoText() async throws {
        try await inEnglish {
            let r = rig()
            r.write(Self.sentence)
            r.host.press(Keys.escape)
            let data = try JSONEncoder().encode(r.store.learning)
            let kept = String(decoding: data, as: UTF8.self)
            #expect(kept.contains("promise") && !kept.contains("quote"))
        }
    }
}

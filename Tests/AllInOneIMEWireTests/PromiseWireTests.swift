@testable import AllInOneIMECore
@testable import AllInOneIMEWire
import Foundation
import Testing

@Suite(.serialized)
struct PromiseWireTests {
    final class Kept: @unchecked Sendable {
        private let lock = NSLock()
        private var drafts: [ReminderDraft] = []

        var all: [ReminderDraft] { lock.withLock { drafts } }

        func add(_ draft: ReminderDraft) { lock.withLock { drafts.append(draft) } }
    }

    private func field(reminders: Kept?) throws -> (WireAutocompleteApp, ComposerSession) {
        let app = try WireAutocompleteApp(offers: false), session = try #require(app.host.session)
        var config = Config.default
        config.uiLanguage = "en"
        config.setOrder([Language.english])
        config.autocomplete = true
        let (made, clock, store) = (config, app.host.clock, app.host.store)
        session.makeAutocomplete = { _ in
            AutocompleteLine(
                store: store, converter: ScriptedCloud.converter(nil, made), loadSettings: { made }, uptime: { clock.now },
                addReminder: reminders.map { kept in { @Sendable draft in kept.add(draft) } }, deliver: { [weak session] in session?.autocompleteReceived($0) })
        }
        try app.send(.blur(sid: 1))
        try app.focus()
        return (app, session)
    }

    @Test func aPromiseWithATimeOffersAReminderThatTabAdds() async throws {
        let kept = Kept(), (app, session) = try field(reminders: kept)
        try app.type("I will send you the report tomorrow at 3pm.")
        app.pass(1)
        try #require(try await app.settle { app.ghost != nil })
        #expect(app.ghost?.hasPrefix("Remind me: ") == true && session.ghostIsOffer, "\(app.ghost ?? "")")
        #expect(app.panelShown)
        #expect(try app.press(WireAutocompleteApp.tab))
        try #require(try await app.settle { !kept.all.isEmpty })
        let draft = try #require(kept.all.first)
        #expect(draft.title.lowercased().contains("report") && draft.hasTime && draft.due?.hour == 15, "\(draft)")
        #expect(app.ghost == nil && !session.ghostIsOffer && app.before == "I will send you the report tomorrow at 3pm.")
    }

    @Test func withoutRemindersNothingIsOffered() async throws {
        let (app, _) = try field(reminders: nil)
        try app.type("I will send you the report tomorrow at 3pm.")
        app.pass(1)
        _ = try await app.settle(0.3) { app.ghost != nil }
        #expect(app.ghost == nil)
    }

    @Test func anAnswerIsNotAnOffer() async throws {
        let (app, session) = try field(reminders: Kept())
        try app.type("3+5=")
        app.pass(1)
        try #require(try await app.settle { app.ghost != nil })
        #expect(app.ghost == "8" && !session.ghostIsOffer)
    }
}

@testable import AllInOneIMECore
@testable import AllInOneIMEWire
import Foundation
import Testing

final class HeldAnswers: @unchecked Sendable {
    private let lock = NSLock()
    private var holds = false
    private var events: [SessionEvent] = []
    private var passed = 0

    var count: Int { lock.withLock { events.count } }
    var passedOn: Int { lock.withLock { passed } }

    func hold() { lock.withLock { holds = true } }

    func add(_ event: SessionEvent, to session: ComposerSession?) {
        let now = lock.withLock { () -> Bool in
            if holds { events.append(event) }
            return !holds
        }
        guard now else { return }
        session?.autocompleteReceived(event)
        lock.withLock { passed += 1 }
    }

    func release(to session: ComposerSession?) {
        let waiting = lock.withLock { () -> [SessionEvent] in
            holds = false
            return events
        }
        for event in waiting { session?.autocompleteReceived(event) }
    }
}

struct SuggestionCaretTests {
    func asked(_ cloud: ScriptedCloud, _ answers: HeldAnswers) async throws -> WireAutocompleteApp {
        let app = try WireAutocompleteApp(offers: false)
        let session = try #require(app.host.session)
        var config = Config.default
        config.uiLanguage = "en"
        config.setOrder([Language.english])
        config.autocomplete = true
        config.cloudAutocompleteMac = ScriptedCloud.pc
        let (made, clock, store) = (config, app.host.clock, app.host.store), converter = ScriptedCloud.converter(cloud, made)
        session.makeAutocomplete = { _ in
            AutocompleteLine(store: store, converter: converter, loadSettings: { made }, uptime: { clock.now },
                             deliver: { [weak session] event in answers.add(event, to: session) })
        }
        app.before = String(repeating: "More of the same goes here. ", count: 30)
        try app.send(.blur(sid: 1))
        try app.focus()
        try #require(try await app.settle { cloud.signInLookups > 0 && answers.passedOn > 0 }, "\(cloud.signInLookups) sign-in lookups")
        try app.type("Sounds good, see you")
        answers.hold()
        app.pass(2)
        try #require(try await app.settle { answers.count > 0 }, "\(app.reads.count) reads, \(cloud.asked.count) asked")
        return app
    }

    @Test(arguments: [false, true])
    func anAnswerThatComesAfterTheCaretMovedIsShownOnlyWhereItWasAskedFor(elsewhere: Bool) async throws {
        var platform = Platform.current
        platform.machineID = ScriptedCloud.pc
        try await Platform.$override.withValue(platform) {
            let answers = HeldAnswers(), app = try await asked(ScriptedCloud(), answers)
            if elsewhere { app.before = "Dear all," }
            answers.release(to: app.host.session)
            _ = try await app.settle(0.3) { false }
            app.pass(1)
            #expect(app.host.ghosts == (elsewhere ? [] : [" tomorrow at noon."]), "\(app.host.ghosts)")
            #expect(app.ghost == (elsewhere ? nil : " tomorrow at noon."))
        }
    }
}

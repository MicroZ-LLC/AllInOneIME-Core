import Foundation
import Testing
@testable import AllInOneIMECore
import AllInOneIMETestSupport

@Suite(.serialized)
struct TeamsAtUnheardClickAcceptanceTests {
    typealias Magic = TeamsAt.Magic
    typealias Backspace = TeamsAt.Backspace
    typealias Typist = TeamsAt.Typist
    typealias Shows = TeamsAt.Shows

    final class Wheel: @unchecked Sendable {
        private let at = Locked<TimeInterval?>(initialState: nil)
        func turn() { at.withLock { $0 = ProcessInfo.processInfo.systemUptime } }
        func used(within seconds: TimeInterval) -> Bool {
            at.withLock { $0.map { ProcessInfo.processInfo.systemUptime - $0 < seconds } ?? false }
        }
    }

    private func typed(_ field: Magic.Field, _ shows: Shows, trigger: String) throws -> Typist {
        let typist = try TeamsAt.typist(field, shows, trigger: trigger, input: .english)
        typist.type("hello")
        try #require(typist.host.document == "hello", "the premise: \(field), \(shows): \(typist.state)")
        return typist
    }

    private func endsWithItsOwn(_ typist: Typist, _ trigger: String) -> Bool {
        TeamsAt.backspace(5, in: typist)
        typist.magicKey()
        return TeamsAt.typedItsOwn(typist, trigger, .english) && typist.host.document.hasPrefix("h")
    }

    @Test(arguments: Backspace.reads, Shows.behind)
    func aClickAfterTheReturnEndsTheRun(field: Magic.Field, shows: Shows) throws {
        let typists = try Magic.allTriggers.map { trigger -> (String, Typist) in
            let typist = try typed(field, shows, trigger: trigger)
            typist.host.send(.blur)
            typist.rig.world.button()
            typist.host.focus()
            return (trigger, typist)
        }
        Thread.sleep(forTimeInterval: LastTyped.clickLetGo + 0.1)
        for (trigger, typist) in typists {
            typist.rig.world.buttonJustBeforeTheNextKey()
            #expect(endsWithItsOwn(typist, trigger),
                    "\(field), \(shows): hello, away, a click, back, \(LastTyped.clickLetGo + 0.1) s, a click, ⌫ x5 \(trigger): \(typist.state)")
        }
    }

    @Test(arguments: Backspace.reads, Shows.behind)
    func theButtonUpOfTheClickThatBroughtTheFocusKeepsTheRecord(field: Magic.Field, shows: Shows) throws {
        for trigger in Magic.allTriggers {
            let typist = try typed(field, shows, trigger: trigger)
            typist.host.send(.blur)
            typist.rig.world.button()
            typist.host.focus()
            typist.rig.world.button()
            TeamsAt.backspace(5, in: typist)
            typist.magicKey()
            #expect(typist.listOpen, "\(field), \(shows): hello, away, a click, back, its button-up, ⌫ x5 \(trigger): \(typist.state)")
        }
    }

    @Test(arguments: Backspace.reads, Shows.behind)
    func aClickWhileAwayKeepsTheRecord(field: Magic.Field, shows: Shows) throws {
        for trigger in Magic.allTriggers {
            let typist = try typed(field, shows, trigger: trigger)
            typist.host.send(.blur)
            typist.rig.world.button()
            typist.host.focus()
            TeamsAt.backspace(5, in: typist)
            typist.magicKey()
            #expect(typist.listOpen, "\(field), \(shows): hello, away, a click, back, ⌫ x5 \(trigger): \(typist.state)")
        }
    }

    @Test(arguments: Backspace.reads, Shows.behind)
    func noButtonTellerAClickTheSystemReportsEndsTheRun(field: Magic.Field, shows: Shows) throws {
        for trigger in Magic.allTriggers {
            let typist = try typed(field, shows, trigger: trigger)
            typist.host.session.services.buttonUsedWithin = nil
            typist.rig.world.buttonJustBeforeTheNextKey()
            #expect(endsWithItsOwn(typist, trigger), "\(field), \(shows): hello, a click (no button teller), ⌫ x5 \(trigger): \(typist.state)")
        }
    }

    @Test(arguments: Backspace.reads, Shows.behind)
    func aButtonTellerTheWheelAloneKeepsTheRun(field: Magic.Field, shows: Shows) throws {
        for trigger in Magic.allTriggers {
            let typist = try typed(field, shows, trigger: trigger)
            let wheel = Wheel()
            typist.host.session.services.buttonUsedWithin = { _ in false }
            typist.host.session.services.pointerUsedWithin = { wheel.used(within: $0) }
            wheel.turn()
            TeamsAt.backspace(5, in: typist)
            typist.magicKey()
            #expect(typist.listOpen, "\(field), \(shows): hello, the wheel, ⌫ x5 \(trigger): \(typist.state)")
        }
    }

    @Test(arguments: Backspace.reads, Shows.behind)
    func aButtonTellerAButtonEndsTheRun(field: Magic.Field, shows: Shows) throws {
        for trigger in Magic.allTriggers {
            let typist = try typed(field, shows, trigger: trigger)
            typist.rig.world.buttonJustBeforeTheNextKey()
            #expect(endsWithItsOwn(typist, trigger), "\(field), \(shows): hello, a click (button teller), ⌫ x5 \(trigger): \(typist.state)")
        }
    }
}

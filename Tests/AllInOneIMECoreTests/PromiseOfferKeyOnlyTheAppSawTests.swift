import Foundation
import Testing
@testable import AllInOneIMECore
import AllInOneIMETestSupport

extension PromiseReminderSessionTests {
    @Test func aKeyOnlyTheAppSawTakesTheOfferDown() async {
        await withInterfaceLanguage("en") {
            let r = rig(), pressed = Locked<TimeInterval?>(initialState: nil), clock = r.clock
            r.host.session.services.keyPressedWithin = { seconds in pressed.withLock { $0 }.map { clock.now - $0 < seconds } ?? false }
            r.write(Self.sentence)
            #expect(r.offers.count == 1, "the premise: \(r.offers)")
            r.clock.advance(0.5)
            pressed.withLock { $0 = clock.now }
            for _ in 0..<4 {
                r.clock.advance(0.6)
                r.host.fireTimers()
            }
            #expect(!r.take(), "Tab is the app's")
            #expect(r.added.titles.isEmpty)
        }
    }
}

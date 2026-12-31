import Foundation
import Testing
@testable import AllInOneIMECore
import AllInOneIMETestSupport

extension AutocompleteTests {
    private final class SystemKeys: @unchecked Sendable {
        var last: TimeInterval?
    }

    private func afterTab() -> (rig: Rig, keys: SystemKeys) {
        let keys = SystemKeys()
        let r = rig()
        let clock = r.clock
        r.host.session.services.keyPressedWithin = { seconds in keys.last.map { clock.now - $0 < seconds } ?? false }
        r.host.type("Hello wor")
        r.pauseEnds(expecting: "ld, how are you?")
        r.clock.advance(0.5)
        keys.last = r.clock.now
        #expect(r.host.press(FakeHost.tab))
        r.pauseEnds(expecting: "x")
        return (r, keys)
    }

    private func timePasses(_ r: Rig, _ seconds: TimeInterval) {
        r.clock.advance(seconds)
        r.host.fireTimers()
    }

    @Test func anUndoOnlyTheAppSawTakesTheNextSuggestionDown() async {
        await withInterfaceLanguage("en") {
            let (r, keys) = afterTab()
            #expect(r.host.ghost != nil)
            timePasses(r, 0.5)
            #expect(r.host.ghost != nil, "nothing pressed: it stays")
            keys.last = r.clock.now
            for _ in 0..<4 { timePasses(r, 0.6) }
            #expect(r.host.ghost == nil, "still up after ⌘Z")
            #expect(!r.host.press(FakeHost.tab), "Tab is the app's")
        }
    }

    @Test func anUndoRightAfterTheNextSuggestionShowsTakesItDownToo() async {
        await withInterfaceLanguage("en") {
            let (r, keys) = afterTab()
            r.clock.advance(0.02)
            keys.last = r.clock.now
            for _ in 0..<4 { timePasses(r, 0.6) }
            #expect(r.host.ghost == nil, "still up after ⌘Z")
        }
    }

    @Test func aKeyOnItsWayToTheInputMethodLeavesTheSuggestionUp() async {
        await withInterfaceLanguage("en") {
            let (r, keys) = afterTab()
            r.clock.advance(0.5)
            keys.last = r.clock.now
            r.clock.advance(0.3)
            r.host.fireTimers()
            #expect(r.host.ghost != nil)
            #expect(r.host.press(FakeHost.tab), "taken")
        }
    }
}

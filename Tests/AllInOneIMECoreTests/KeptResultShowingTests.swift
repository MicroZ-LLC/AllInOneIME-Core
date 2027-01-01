import AllInOneIMETestSupport
import Foundation
import Testing
@testable import AllInOneIMECore

struct KeptResultShowingTests {
    @Test func theTimerForgetsAResultOnlyOnceNoFieldShowsIt() throws {
        let world = KRWorld(language: "en")
        var rig: KRRig? = KRRig(world)
        try rig?.ask()
        world.now += KeptResultStore.life + 1
        world.runScheduled()
        #expect(!world.store.isEmpty)
        rig = nil
        world.now += KeptResultStore.life + 1
        world.runScheduled()
        #expect(world.store.isEmpty)
    }
}

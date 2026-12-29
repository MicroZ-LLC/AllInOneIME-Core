import Foundation
import Testing
@testable import AllInOneIMECore
import AllInOneIMETestSupport

@Suite(.serialized, FrontContextOn())
struct AutocompleteRepairShortcutSumAcceptanceTests {
    @Test(arguments: [true, false])
    func r1_aSumInTheOtherDraftShowsNoGrayTextAfterAShortcut(shortcut: Bool) async {
        await withInterfaceLanguage("en") {
            let rig = AutocompleteChatRig()
            rig.type(AutocompleteChatToday.draft)
            rig.es.clock.advance(0.3)
            if shortcut { rig.used.use(.systemShortcut) }
            rig.host.document = "The total is 12*3="
            rig.pauseEnds(after: 0.3)
            #expect(rig.nothingGoes() && rig.reader.runs == 0)
            #expect(rig.host.ghost == (shortcut ? nil : "→ 36"))
        }
    }
}

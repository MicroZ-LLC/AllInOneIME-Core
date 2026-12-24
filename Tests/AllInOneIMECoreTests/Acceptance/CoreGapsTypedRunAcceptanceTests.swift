import Foundation
import Testing
@testable import AllInOneIMECore
import AllInOneIMETestSupport

@Suite(.serialized)
struct CoreGapsTypedRunAcceptanceTests {
    typealias Magic = MagicKeyAtStartAcceptanceTests
    typealias Backspace = WebViewApps079BackspaceAcceptanceTests

    @Test(arguments: Backspace.reads)
    func aBackspaceInOneFieldDoesNotDistrustAnotherFieldsText(field: Magic.Field) throws {
        let typist = Backspace.Typist(field, .truthful)
        Backspace.run(["1", "⌫"], in: typist)
        typist.rig.newField("100")
        Backspace.run(["0", "⌫"], in: typist)
        try #require(typist.host.document == "100", "the premise: the new field tells its own text")
        typist.magicKey()
        #expect(typist.typedItsOwn("@") && typist.host.document == "100@",
                "\(field): 1 ⌫ in one field, then in another with 100 in it 0 ⌫ @: the command list opened after text instead of \"@\" going in: \(typist.state)")
    }

    @Test(arguments: Backspace.reads)
    func aClickTheSystemToldOfBeforeTheNextKeyEndsTheOldRun(field: Magic.Field) throws {
        let rig = Magic.Rig(field, trigger: "@", input: .chinese)
        try Magic.check(rig, types: .chinese)
        rig.type(" ")
        rig.host.document = "1"
        rig.world.button()
        rig.type("1")
        rig.press(Backspace.backspace)
        rig.host.document.removeLast()
        rig.type(".")
        #expect(rig.idle && rig.document == "1.",
                "\(field): a space, a click back after a 1, 1 ⌫ .: the mark came out after the old space as Chinese punctuation, not \".\" after the 1: \(rig.state)")
    }

    @Test(arguments: Backspace.reads)
    func aClickTheSessionHeardOfBeforeTheNextKeyEndsTheOldRun(field: Magic.Field) throws {
        let rig = Magic.Rig(field, trigger: "@", input: .chinese)
        try Magic.check(rig, types: .chinese)
        rig.type(" ")
        rig.host.document = "1"
        rig.clickInTheField()
        rig.type("1")
        rig.press(Backspace.backspace)
        rig.host.document.removeLast()
        rig.type(".")
        #expect(rig.idle && rig.document == "1.",
                "\(field): a space, a click back after a 1, 1 ⌫ .: the mark came out as Chinese punctuation, not \".\" after the 1: \(rig.state)")
    }
}

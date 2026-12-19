import Foundation
import Testing
@testable import AllInOneIMECore
import AllInOneIMETestSupport

// What the session remembers of the characters typed (`LastTyped`) must not outlive the field or the caret it was typed
// at (Core PR #19's review, 0.7.9 core-gaps round). The rule is the product's one: the character before the caret, as the
// field tells it, decides the magic key and digit punctuation, except where the field is known to be behind a ⌫, where the
// memory of what was typed decides (WebViewApps079BackspaceAcceptanceTests, R7); the same in every app and field.
//
//   - A ⌫'s distrust of a field belongs to the field the ⌫ was in: in another field the field's text decides at once.
//   - A click the system told of (a button used since, no event: `SessionServices.buttonUsedWithin`) moved the caret: what
//     was typed before it is not before the caret any more, as a click the session heard of (`SessionEvent.pointerDown`)
//     makes it.
//
// The rig is the Backspace acceptance tests' (`Typist`, `Magic.Rig`): a field's session, the app typing what the session
// lets through, the field's ⌫ shown as the test says.
@Suite(.serialized)
struct CoreGapsTypedRunAcceptanceTests {
    typealias Magic = MagicKeyAtStartAcceptanceTests
    typealias Backspace = WebViewApps079BackspaceAcceptanceTests

    // MARK: - A ⌫ in one field, the first keys of another

    /// "1 ⌫" in one field, then another field with "100" in it that tells the truth: "0 ⌫ @" there is the key's own
    /// character after "100" (the field's own text is what is before the caret), not the command list.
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

    // MARK: - A click the system told of between two typed characters

    /// Chinese input: a space typed, then the caret moved by a click the system told of (no event) to after an existing
    /// "1", "1" typed and ⌫: "." follows the "1" the field tells, the ASCII mark, not the old space's Chinese "。".
    @Test(arguments: Backspace.reads)
    func aClickTheSystemToldOfBeforeTheNextKeyEndsTheOldRun(field: Magic.Field) throws {
        let rig = Magic.Rig(field, trigger: "@", input: .chinese)
        try Magic.check(rig, types: .chinese)
        rig.type(" ")
        rig.host.document = "1"  // the click put the caret after an existing "1"
        rig.world.button()
        rig.type("1")
        rig.press(Backspace.backspace)
        rig.host.document.removeLast()  // the field shows the ⌫
        rig.type(".")
        #expect(rig.idle && rig.document == "1.",
                "\(field): a space, a click back after a 1, 1 ⌫ .: the mark came out after the old space as Chinese punctuation, not \".\" after the 1: \(rig.state)")
    }

    /// Control: the same where the session hears of the click (`SessionEvent.pointerDown`): the ASCII mark.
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

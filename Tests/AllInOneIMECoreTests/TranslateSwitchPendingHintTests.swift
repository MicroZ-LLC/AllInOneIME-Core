import Testing

@testable import AllInOneIMECore

@Suite(.serialized, SuggestionsOneAtATime())
struct TranslateSwitchPendingHintTests {
    @Test(arguments: [true, false])
    func theHintAsksTheSwitchAgain(_ staysOn: Bool) async {
        await withInterfaceLanguage("en") {
            let hint = "Hold to translate"
            let world = SuggestionsWorld(input: .chinese)
            let field = world.field { $0.suggestions.holdHint = { hint } }
            let before = field.host.outputs.count
            TranslateAsYouTypeSwitchHoldAcceptanceTests.shift(field, down: true)
            world.config.translateAsYouType = staysOn
            TranslateAsYouTypeSwitchHoldAcceptanceTests.wait(1.1, field)
            let said = field.host.outputs.dropFirst(before).map { "\($0)" }
            #expect(said.contains { $0.contains(hint) } == staysOn, "\(said)")
        }
    }
}

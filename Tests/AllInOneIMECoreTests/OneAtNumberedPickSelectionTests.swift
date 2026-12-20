import Testing
@testable import AllInOneIMECore

extension OneAtTests {
    @Test func aNumberedPickWaitsForTheSelectionReadAsAClickDoes() async throws {
        try await withInterfaceLanguage("en") {
            let optionOne = KeyEvent(keyCode: 0x12, characters: "¡", charactersIgnoringModifiers: "1", modifiers: .option)
            let host = reading(selected: true)
            let first = try #require(host.composer.oneAtVisible.first)
            #expect(host.press(optionOne), "taken at once")
            #expect(host.composer.selectionPending && host.composer.parkedForSelection == .row(first),
                    "parked on its row, the read still awaited: \(String(describing: host.composer.parkedForSelection))")
            #expect(host.document == "hello there" && !host.composer.isLevelTwo, "nothing done on the key")
            host.answerFieldReads()
            let clicked = reading(selected: true)
            _ = clicked.composer.choose(index: 0)
            clicked.answerFieldReads()
            #expect(host.composer.selection?.text == "hello there" && clicked.composer.selection?.text == "hello there",
                    "the selection kept, not dropped")
            #expect(host.composer.draft == clicked.composer.draft && host.composer.draftCommand == clicked.composer.draftCommand
                    && host.composer.isLevelTwo == clicked.composer.isLevelTwo,
                    "as the click: \(host.composer.draft) / \(clicked.composer.draft)")
            #expect(host.platformActions.isEmpty)
        }
    }
}

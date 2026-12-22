import Foundation
import Testing
@testable import AllInOneIMECore
import AllInOneIMETestSupport

@Suite(.serialized, SuggestionsOneAtATime())
struct MagicChordReplacesCharacterCompletionsAcceptanceTests {
    typealias Suite = CommandSuggestionsSessionTests

    static let hashTickets = #"""
        printf '#J12\tFix login\n'
        printf '#J123\tSlow search\n'
        """#

    static func source(_ prefix: String) throws -> CompletionSource {
        let program = try Suite.Program(hashTickets)
        let command = Suite.jira(program) { $0.prefix = prefix }
        return try #require(try command.suggestionSource?.get())
    }

    static func config(trigger: String, chord: KeyShortcut?) -> Config {
        var config = Config.default
        config.commandTrigger = trigger
        config.magicChord = chord
        return config
    }

    @Test func aSourceStartingWithTheCharacterIsInactiveOnlyWithoutACombination() throws {
        let source = try Self.source("#J")
        #expect(source.inactiveReason(Self.config(trigger: "#", chord: nil)) != nil)
        #expect(source.inactiveReason(Self.config(trigger: "#", chord: MagicChordAcceptanceTests.chord)) == nil)
        #expect(source.inactiveReason(Self.config(trigger: "@", chord: MagicChordAcceptanceTests.chord)) == nil)
        #expect(source.inactiveReason(Self.config(trigger: "@", chord: nil)) == nil)
    }

    @Test func aSourceWithoutAChordStaysInactiveUnderTheCharacter() throws {
        let source = try Self.source("#J")
        var config = Config.default
        config.commandTrigger = "#"
        #expect(source.inactiveReason(config) != nil)
    }

    @Test func withACombinationTheCompletionsOfThatSourceAreOffered() async throws {
        try await withInterfaceLanguage("en") {
            let program = try Suite.Program(Self.hashTickets)
            let world = SuggestionsWorld()
            world.config.commandTrigger = "#"
            world.config.magicChord = MagicChordAcceptanceTests.chord
            defer { UIText.commandTrigger = "@" }
            let command = Suite.jira(program) { $0.prefix = "#J" }
            world.switches.commands = [command]
            let field = world.field()
            field.type("x #J1")
            #expect(field.settle(timeout: Suite.wait) { Set(field.rows.map(\.text)).isSuperset(of: ["#J12", "#J123"]) },
                    "\(field.rows.map(\.text)), \(program.calls)")
            #expect(field.host.composer.draft.isEmpty, "no command list: \(field.host.composer.draft)")
        }
    }

    @Test func afterChoosingTheCharacterTheSourceLosesToIt() async throws {
        try await withInterfaceLanguage("en") {
            let program = try Suite.Program(Self.hashTickets)
            let world = SuggestionsWorld()
            world.config.commandTrigger = "#"
            world.config.magicChord = MagicChordAcceptanceTests.chord
            world.config.chooseCommandTrigger("#")
            defer { UIText.commandTrigger = "@" }
            let command = Suite.jira(program) { $0.prefix = "#J" }
            world.switches.commands = [command]
            let field = world.field()
            field.type("x #J1")
            field.idle(0.5)
            #expect(field.rows.isEmpty && program.calls.isEmpty, "\(field.rows.map(\.text)), \(program.calls)")
        }
    }
}

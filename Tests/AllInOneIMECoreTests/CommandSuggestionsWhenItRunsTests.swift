import Foundation
import Testing
@testable import AllInOneIMECore
import AllInOneIMETestSupport

extension SuggestionsSessionTests {
    @Test func theSettingsSayWhenTheProgramRuns() async throws {
        try await inEnglish {
            for terms in [PlatformTerms.mac, .windows] {
                let field = try #require(SettingsSchema.commandSchema(terms).first { $0.id == "suggestionsProgram" })
                let text = try #require(field.value?.string)
                #expect(text.contains("for its list when a text field gets the focus (it may be a password field: nothing of the field is given to it), then at the refresh interval"),
                        "\(text)")
                #expect(text.contains("with what you type after the prefix as one argument, never in a password field"), "\(text)")
                #expect(!text.contains("when you type the prefix"), "\(text)")
            }
            let jira = CustomCommand(name: "jira", type: .suggestions, argv: ["jira-list"], prefix: "JIRA-")
            #expect(jira.suggestionsState(.default, status: nil)?.text == "Not loaded yet: it loads when a text field next gets the focus.")
        }
    }

    @Test func theListLoadsAtTheFocusAndQueriesNeverInAPasswordField() async throws {
        try await inEnglish {
            let programs = CommandsFromAnotherMacTests.Programs()
            let world = SuggestionsWorld()
            var jira = CommandsFromAnotherMacTests.jira()
            (jira.query, jira.queryMinChars) = (true, 1)
            world.switches.commands = [jira]
            let field = world.field { $0.suggestions.commandRuntime = programs }
            #expect(field.settle { !programs.all.isEmpty }, "the list, at the focus")
            #expect(programs.all == [CommandsFromAnotherMacTests.Programs.Run(argv: CommandsFromAnotherMacTests.program)],
                    "nothing typed, no argument: \(programs.all)")

            typeAsTheMac("JIRA-12", into: field, passwordField: true)
            field.idle()
            #expect(programs.all.count == 1 && field.rows.isEmpty, "\(programs.all)")
            world.secureInputAnywhere = true
            field.host.focus()
            field.host.document = ""
            field.type("JIRA-12")
            field.idle()
            #expect(programs.all.count == 1 && field.rows.isEmpty, "\(programs.all)")

            world.secureInputAnywhere = false
            field.host.focus()
            field.host.document = ""
            typeAsTheMac("JIRA-12", into: field, passwordField: false)
            #expect(field.settle { programs.all.contains { $0.query != nil } }, "\(programs.all)")
            #expect(programs.all.compactMap(\.query).allSatisfy { "12".hasPrefix($0) }, "\(programs.all)")
        }
    }
}

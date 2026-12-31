import Testing
@testable import AllInOneIMECore

struct SuggestionsChatProgramTests {
    @Test(arguments: AppClass.chatPrograms.sorted())
    func aChatForReplyIsAChatForSuggestions(program: String) {
        for id in ["win:\(program)", "win:\(program.uppercased())", "win:\(program)!App"] {
            #expect(AppClass(app: id) == .chat && SuggestionsAppClass(app: id, terminal: false) == .chat, "\(id)")
        }
    }
}

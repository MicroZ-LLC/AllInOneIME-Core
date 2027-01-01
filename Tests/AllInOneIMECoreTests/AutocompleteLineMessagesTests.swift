import Foundation
import Testing

@testable import AllInOneIMECore

struct AutocompleteLineMessagesTests {
    @Test func theHostsReaderOfMessagesIsTheSessions() throws {
        let asked = Locked(initialState: [String?]())
        let message = ChatTranscript.Message(speaker: .them, text: "Lunch at one?")
        let line = AutocompleteLine(
            store: AutocompleteStore(), converter: Converter(loadConfig: { .default }), loadSettings: { .default },
            recentMessages: { app in
                asked.withLock { $0.append(app) }
                return { stopped in stopped() ? [] : [message] }
            }, deliver: { _ in })
        defer { line.close() }
        let read = try #require(line.session.services.recentMessages("win:slack.exe"))
        #expect(read { false } == [message])
        #expect(read { true }.isEmpty)
        #expect(asked.withLock { $0 } == ["win:slack.exe"])
    }
}

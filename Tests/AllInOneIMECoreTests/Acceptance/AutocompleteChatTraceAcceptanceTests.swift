import Foundation
import Testing
@testable import AllInOneIMECore
import AllInOneIMETestSupport

@Suite(.serialized, FrontContextOn())
struct AutocompleteChatTraceAcceptanceTests {
    typealias Message = ChatTranscript.Message

    static func noted(_ rig: AutocompleteChatRig) -> [(sink: String, text: String)] {
        rig.store.flush()
        var entries = rig.es.sinks().entries.filter { !$0.sink.hasPrefix("HTTP") }
        entries += rig.preferences.texts.map { ("preferences", $0) }
        entries.append(("config", (try? JSONEncoder().encode(rig.es.config.withLock { $0 })).map { String(decoding: $0, as: UTF8.self) } ?? ""))
        entries.append(("session", String(describing: rig.host.session.autocomplete)))
        return entries
    }

    enum End: String, CaseIterable, Sendable { case taken, wavedAway, typedOn, keyDuringTheRead, late }

    @Test(arguments: End.allCases)
    func p22_noTextOfAMessageIsLeftAnywhere(_ end: End) async {
        await withInterfaceLanguage("en") {
            let words = (0..<3).map { _ in "zq" + ESSentinel.letters(8) }
            let rig = AutocompleteChatRig(messages: words.map { Message(speaker: .them, text: "Is \($0) on for Friday") })
            if end == .keyDuringTheRead || end == .late { rig.reader.holds(words.map { Message(speaker: .them, text: "Is \($0) on") }) }
            rig.write("See you")
            rig.pauseEnds()
            switch end {
            case .keyDuringTheRead:
                #expect(rig.readerRuns())
                rig.type("x")
                rig.readerEnds()
                #expect(rig.nothingGoes())
            case .late:
                rig.answered()
                rig.readerEnds()
                #expect(rig.nothingGoes(beyond: 1))
            case .taken, .wavedAway, .typedOn:
                rig.answered()
                #expect(words.allSatisfy { rig.user.contains($0) } && rig.host.ghost == " tomorrow at noon.")
                rig.es.clock.advance(1)
                if end == .taken { rig.host.press(FakeHost.tab) }
                if end == .wavedAway { rig.host.press(FakeHost.escape) }
                if end == .typedOn { rig.type(" to") }
            }
            let noted = Self.noted(rig)
            #expect(noted.contains { $0.sink == "log" } && noted.contains { $0.sink == "preferences" } && noted.contains { $0.sink == "config" })
            for word in words {
                #expect(noted.allSatisfy { !ESScan.holds($0.text, word) }, "\(noted.filter { ESScan.holds($0.text, word) }.map(\.sink))")
            }
            #expect(rig.store.kept(for: Autocomplete.Context(before: "See you"), in: ESRig.chatApp) == nil, "no suggestion is kept")
        }
    }

    @Test func p22_theLogHasTheNumberOfMessagesAndCharactersAndTheSeconds() async {
        await withInterfaceLanguage("en") {
            let texts = (1...7).map { String(repeating: "word", count: 11 + $0) }
            let count = texts.map(\.count).reduce(0, +)
            let rig = AutocompleteChatRig(messages: texts.map { Message(speaker: .them, text: $0) })
            rig.type("See you")
            rig.pauseEndsAndAnswerComes()
            let lines = rig.es.sinks().entries.filter { $0.sink == "log" }.map(\.text)
            let expected = #"autocomplete \d+: 7 messages \(\#(count) characters\) read in \d+\.\d+s"#
            #expect(lines.contains { $0.range(of: expected, options: .regularExpression) != nil }, "\(lines.suffix(8))")
        }
    }

    @Test func p22_eachRequestReadsAgainAndCarriesNothingOfTheLastOne() async {
        await withInterfaceLanguage("en") {
            let rig = AutocompleteChatRig()
            rig.type("See you")
            rig.pauseEndsAndAnswerComes()
            rig.reader.gives([])
            rig.type(" again")
            rig.pauseEndsAndAnswerComes()
            #expect(rig.reader.runs == 2 && rig.requests.count == 2)
            #expect(rig.user == "<before>See you again</before>")
        }
    }
}

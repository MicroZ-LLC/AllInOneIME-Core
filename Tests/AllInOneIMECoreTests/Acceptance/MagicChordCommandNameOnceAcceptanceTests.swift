import AllInOneIMETestSupport
import Testing
@testable import AllInOneIMECore

@Suite(.serialized, SuggestionsOneAtATime())
struct MagicChordCommandNameOnceAcceptanceTests {
    typealias Chord = MagicChordAcceptanceTests

    static func rows(byChord: Bool, language: String) async -> [PanelModel.Row] {
        await withInterfaceLanguage(language) {
            let host = Chord.host(trigger: "@", chord: byChord ? Chord.chord : nil) { $0.uiLanguage = language }
            host.press(byChord ? Chord.chordKey : FakeHost.at)
            host.type("summarize this")
            return host.panel?.rows ?? []
        }
    }

    @Test(arguments: [("en", "Improve", "", "@improve"), ("zh-Hans", "润色", "improve", "@improve")])
    func theRowOfTheRewrite(_ language: String, _ title: String, _ byChord: String, _ byCharacter: String) async throws {
        let chord = try #require(await Self.rows(byChord: true, language: language).first { $0.text == title })
        let character = try #require(await Self.rows(byChord: false, language: language).first { $0.text == title })
        #expect(chord.comment == byChord && character.comment == byCharacter, "\(chord), \(character)")
    }
}

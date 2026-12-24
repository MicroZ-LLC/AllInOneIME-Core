import Foundation
import Testing
@testable import AllInOneIMECore
import AllInOneIMETestSupport

@Suite(.serialized, SuggestionsOneAtATime())
struct MagicChordRestoredDraftAcceptanceTests {
    typealias Chord = MagicChordAcceptanceTests

    static func commits(_ effects: [Composer.Effect]) -> [String] {
        effects.compactMap { if case let .commit(text) = $0 { text } else { nil } }
    }

    static func hostAfterAClosedChordPanel() -> FakeHost {
        let host = Chord.host()
        #expect(host.press(Chord.chordKey))
        #expect(host.composer.draft == "~" && host.composer.draftOpenedByChord)
        host.type("tr")
        #expect(host.press(FakeHost.escape))
        #expect(host.document == "tr" && Chord.idle(host), "document \(host.document.debugDescription)")
        return host
    }

    @Test func aDraftRestoredWithACombinationCommitsWithoutTheCharacter() async throws {
        try await Chord.inEnglish {
            let host = Self.hostAfterAClosedChordPanel()
            let restored = try #require(host.composer.restoreDraft(.note, text: "hi"))
            #expect(!restored.isEmpty && host.composer.draft == "~note hi", "draft \(host.composer.draft.debugDescription)")
            let committed = Self.commits(host.composer.commitAll())
            #expect(committed == ["note hi"], "committed \(committed)")
        }
    }

    @Test func aDraftRestoredAfterTheCharacterIsChosenKeepsItsTrigger() async throws {
        try await Chord.inEnglish {
            let host = Self.hostAfterAClosedChordPanel()
            (host.composer.magicChord, host.composer.commandTriggerOn) = (nil, true)
            let restored = try #require(host.composer.restoreDraft(.note, text: "hi"))
            #expect(!restored.isEmpty && host.composer.draft == "~note hi", "draft \(host.composer.draft.debugDescription)")
            let committed = Self.commits(host.composer.commitAll())
            #expect(committed == ["~note hi"], "the closed panel leaves no mark: committed \(committed)")
        }
    }

    @Test func aDraftOpenedByTheChordStillCommitsWithoutItsTrigger() async {
        await Chord.inEnglish {
            let host = Chord.host()
            #expect(host.press(Chord.chordKey))
            host.type("tr")
            let committed = Self.commits(host.composer.commitAll())
            #expect(committed == ["tr"], "committed \(committed)")
        }
    }
}

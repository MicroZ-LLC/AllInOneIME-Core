import AllInOneIMETestSupport
import Testing
@testable import AllInOneIMECore

@Suite(.serialized, SuggestionsOneAtATime())
struct StartGameMagicKeyTests {
    typealias Chord = MagicChordAcceptanceTests

    @Test(arguments: ["@", "~"])
    func theCharacterOpensAndOnlyTheWordsAfterItAreTold(trigger: String) {
        let host = Chord.host(trigger: trigger, chord: nil)
        #expect(host.composer.wordsAfterMagicKey == nil)
        host.press(TriggerPunctuationAcceptanceTests.key(trigger))
        #expect(host.composer.wordsAfterMagicKey == "")
        host.type(StartGame.sum)
        #expect(host.composer.wordsAfterMagicKey == StartGame.sum)
    }

    @Test(arguments: ["@", "~"])
    func theCombinationOpensAndOnlyTheWordsAfterItAreTold(trigger: String) {
        let host = Chord.host(trigger: trigger)
        #expect(host.composer.wordsAfterMagicKey == nil)
        host.press(Chord.chordKey)
        #expect(host.composer.wordsAfterMagicKey == "")
        host.type(StartGame.sum)
        #expect(host.composer.wordsAfterMagicKey == StartGame.sum)
    }

    @Test(arguments: ["@", "~"])
    func withACombinationTheCharacterIsText(trigger: String) {
        let host = Chord.host(trigger: trigger)
        host.press(TriggerPunctuationAcceptanceTests.key(trigger))
        host.type(StartGame.sum)
        #expect(host.composer.wordsAfterMagicKey == nil, "\(host.composer.draft)")
    }

    @Test(arguments: [true, false])
    func aSentenceBeginningWithTheCharacterIsTheMagicKeyOnlyWithoutACombination(byCharacter: Bool) {
        let composer = MagicChordReplacesCharacterTranslateModeAcceptanceTests.englishComposer(byCharacter: byCharacter)
        MagicChordReplacesCharacterTranslateModeAcceptanceTests.type("~hi", composer)
        #expect(composer.isComposing && composer.draft.hasPrefix("~"), "\(composer.draft)")
        #expect(composer.wordsAfterMagicKey == (byCharacter ? "hi" : nil))
    }
}

import AllInOneIMETestSupport
import Foundation
import Testing
@testable import AllInOneIMECore

struct TwoCommandsLikeOneAcceptanceTests {
    typealias Rig = TwoCommandsRig

    @Test(arguments: TwoCommands.some)
    func withoutATextNoRequestStartsAsWithOneCommandAlone(_ pair: TwoCommands) async {
        await withInterfaceLanguage("en") {
            for (names, note) in [(pair.opening, "the premise: one command alone"), (pair.written + " ", "both commands")] {
                let rig = Rig(pair)
                rig.open(names)
                rig.host.press(FakeHost.enter)
                rig.settleRequest()
                #expect(rig.rig.requests == 0, "\(note): \(rig.rig.requests) requests")
                #expect(rig.composer.phase == .drafting && rig.composer.draft == names && rig.host.panel != nil, "\(note): \(rig.state)")
            }
        }
    }

    @Test(arguments: TwoCommands.some.filter { $0.leads == .translate })
    func fromTheNoticeOfAMissingLanguageTheTextGoesInWithoutTheName(_ pair: TwoCommands) async {
        await withInterfaceLanguage("en") {
            for key in [FakeHost.enter, FakeHost.space, Rig.key("0")] {
                func putIn(_ names: String) -> String {
                    let rig = Rig(pair) { $0.outputLanguages = [.english] }
                    rig.open(names + Rig.text)
                    rig.host.press(FakeHost.enter)
                    #expect(rig.composer.failureFixedIn == .translationLanguages && rig.rig.requests == 0, "the premise: \(rig.composer.phase)")
                    #expect(rig.listed == [Rig.text], "\(rig.listed)")
                    rig.host.press(key)
                    #expect(rig.composer.phase == .idle, "the premise: \(rig.composer.phase)")
                    return rig.host.document
                }
                let alone = putIn(pair.opening), both = putIn(pair.written + " ")
                #expect(alone == Rig.text, "the premise: one command alone, key \(key.keyCode)")
                #expect(both == Rig.text, "key \(key.keyCode)")
            }
        }
    }

    @Test(arguments: TwoCommands.some)
    func aConversationTakenElsewhereHoldsTheTextOnceAndNoName(_ pair: TwoCommands) async throws {
        try await withInterfaceLanguage("en") {
            for (selecting, text) in [(false, Rig.text), (true, Rig.selected)] {
                for (names, note) in [(pair.opening, "the premise: one command alone"), (pair.written + " ", "both commands")] {
                    let rig = Rig(pair, selecting: selecting)
                    try rig.ask(names + (selecting ? "" : text))
                    let copied = rig.composer.handOff(to: .copy).compactMap { if case let .copy(text) = $0 { text } else { nil } }
                    let conversation = try #require(copied.first, "\(note): nothing was copied")
                    #expect(Rig.times(text, in: conversation) == 1 && !conversation.contains(pair.alsoSecond),
                            "\(note), selecting \(selecting): \(conversation)")
                }
            }
        }
    }
}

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
                #expect(rig.host.panel?.detail == "Type something after the command", "\(note): \(rig.host.panel?.detail ?? "-")")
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

    @Test(arguments: TwoCommands.some.filter { $0.leads == .improve }, [[OutputLanguage.english], []])
    func withNoLanguageToTranslateIntoItIsTheRequestOfImproveAlone(_ pair: TwoCommands, _ languages: [OutputLanguage]) async throws {
        try await withInterfaceLanguage("en") {
            for selecting in [false, true] {
                func asked(_ names: String) throws -> (first: RASent, second: RASent, hint: String?, rows: [PanelModel.Row], title: String?) {
                    let rig = Rig(pair, selecting: selecting) { $0.outputLanguages = languages }
                    rig.open(names + (selecting ? "" : Rig.text))
                    let hint = rig.hint
                    try rig.act()
                    let (rows, title) = (rig.rows, rig.host.panel?.chat?.title)
                    rig.type("shorter")
                    try rig.act(answering: ["Until then."])
                    #expect(rig.rig.requests == 2)
                    return (try rig.sent(0), try rig.sent(1), hint, rows, title)
                }
                let alone = try asked(pair.opening), both = try asked(pair.written + " ")
                #expect(alone.first.system.contains(PresetCommand.improve.defaultPrompt(language: "en")), "the premise")
                #expect(!alone.first.system.contains("Target language"), "the premise")
                #expect(both.hint == alone.hint && alone.hint != nil, "selecting \(selecting)")
                #expect(both.first.system == alone.first.system, "selecting \(selecting)")
                #expect(both.first.messages.map(\.text) == alone.first.messages.map(\.text), "selecting \(selecting)")
                #expect(both.second.system == alone.second.system && both.second.messages.map(\.text) == alone.second.messages.map(\.text),
                        "the follow-up, selecting \(selecting)")
                #expect(both.rows == alone.rows && both.title == alone.title, "selecting \(selecting): \(both.title ?? "-") \(both.rows.map(\.text))")
            }
        }
    }
}

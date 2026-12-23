import AllInOneIMETestSupport
import Testing
@testable import AllInOneIMECore

@Suite(.serialized)
struct SelectionEscapeFooterAcceptanceTests {
    typealias Rig = SelectionReadRig
    typealias Off = SelectionSwitchedOffAcceptanceTests

    enum Found: CaseIterable, Sendable {
        case readEnded, landed
    }

    static let words = [(language: "en", stays: "the selection stays", typed: "Esc as typed"),
                        (language: "zh-Hans", stays: "选中的文字不变", typed: "Esc 原样输入")]

    static func reading(_ magicKey: Rig.MagicKey, told: Rig.Told, selected: Bool, rows: Bool, chinese: Bool = false,
                        language: String) -> Rig {
        Rig(magicKey, told: told, selected: selected, chinese: chinese, language: language) { services in
            guard !rows else { return }
            let load = services.loadSettings
            services.loadSettings = {
                var config = load()
                config.appProfiles = ["com.example.editor": AppProfile(noAI: true)]
                return config
            }
        }
    }

    static func expectFooterTellsTheTruth(_ rig: Rig, _ words: (language: String, stays: String, typed: String), _ note: String,
                                          sourceLocation: SourceLocation = #_sourceLocation) {
        let footer = rig.host.panel?.footer ?? "no panel", before = rig.host.document
        rig.press(FakeHost.escape)
        let stays = rig.host.document == before
        #expect(!rig.composer.isComposing, "\(note)", sourceLocation: sourceLocation)
        #expect(footer.contains(words.stays) == stays, "\(note): stays \(stays), footer \(footer)", sourceLocation: sourceLocation)
        #expect(footer.contains(words.typed) == !stays, "\(note): stays \(stays), footer \(footer)", sourceLocation: sourceLocation)
    }

    @Test(arguments: words.indices, [true, false])
    func theFooterSaysWhatEscapeDoes(index: Int, rows: Bool) async {
        let words = Self.words[index]
        await withInterfaceLanguage(words.language) {
            for (magicKey, found) in Rig.MagicKey.allCases.flatMap({ key in Found.allCases.map { (key, $0) } }) {
                for (told, selected) in [(Rig.Told.notEmpty, true), (.untold, true), (.untold, false), (.empty, false)] {
                    let note = "\(magicKey), \(found), told \(told), selected \(selected)"
                    let rig = Self.reading(magicKey, told: told, selected: selected, rows: rows, language: words.language)
                    rig.type("zzqx vvkj wwpq xxyz")
                    if found == .readEnded { rig.press(Rig.left) } else { rig.host.answerFieldReads() }
                    #expect(!rig.composer.selectionPending && rig.composer.oneAt != nil, "the premise, \(note)")
                    #expect((rig.host.panel?.rows.isEmpty == false) == rows, "the premise, \(note): \(rig.shown)")
                    Self.expectFooterTellsTheTruth(rig, words, note)
                }
            }
        }
    }

    @Test(arguments: words.indices)
    func withLettersBeingComposedItNeverPromisesAsTypedOverASelection(index: Int) async {
        let words = Self.words[index]
        await withInterfaceLanguage(words.language) {
            for told in [Rig.Told.notEmpty, .untold] {
                for letters in ["gaiduanyidian", "zzqx"] {
                    let rig = Self.reading(.at, told: told, selected: true, rows: true, chinese: true, language: words.language)
                    rig.type("fanyi gaiduanyidian ")
                    rig.press(Rig.left)
                    rig.type(letters)
                    #expect(rig.composer.engineState.isComposing && !rig.composer.selectionPending, "the premise: \(rig.shown)")
                    let footer = rig.host.panel?.footer ?? "no panel"
                    rig.press(FakeHost.escape)
                    #expect(rig.host.document == rig.document, "told \(told), \(letters)")
                    #expect(!footer.contains(words.typed), "told \(told), \(letters): \(footer)")
                }
            }
        }
    }

    @Test(arguments: words.indices, [true, false])
    func whileReadingItNeverPromisesAsTypedOverASelectionThatWasTold(index: Int, rows: Bool) async {
        let words = Self.words[index]
        await withInterfaceLanguage(words.language) {
            let rig = Self.reading(.at, told: .notEmpty, selected: true, rows: rows, language: words.language)
            rig.type("zzqx vvkj wwpq xxyz")
            let footer = rig.host.panel?.footer ?? "no panel"
            rig.press(FakeHost.escape)
            rig.host.answerFieldReads()
            #expect(rig.host.document == rig.document)
            #expect(!footer.contains(words.typed), "\(footer)")
        }
    }

    @Test(arguments: Off.Off.allCases, words.indices)
    func withTheSelectedTextOffItSaysTheSame(off: Off.Off, index: Int) async {
        let words = Self.words[index]
        await withInterfaceLanguage(words.language) {
            for selected in [true, false] {
                let (host, _, context) = Off.open(off, .at, selected: selected, follows: true, language: words.language)
                let document = host.document
                Off.type("make it shorter", host, context)
                let footer = host.panel?.footer ?? "no panel"
                host.press(FakeHost.escape, with: context)
                #expect((host.document == document) == selected, "\(host.document)")
                #expect(footer.contains(words.stays) == selected && footer.contains(words.typed) == !selected, "selected \(selected): \(footer)")
            }
        }
    }

    @Test(arguments: words.indices)
    func withLettersThatHaveNoCandidatesItNeverPromisesAsTypedOverASelection(index: Int) async {
        let words = Self.words[index]
        await withInterfaceLanguage(words.language) {
            let engine = FakeEngine()
            engine.dictionary["zzqx"] = []
            let (host, _, context) = Off.open(.everywhere, .at, selected: true, follows: true, language: words.language, engine: engine)
            let document = host.document
            LettersBeingTypedKeepTheirSpaceAcceptanceTests.tapShift(host)
            Off.type("zzqx", host, context)
            #expect(host.composer.engineState.isComposing && host.composer.engineState.candidates.isEmpty, "the premise")
            let footer = host.panel?.footer ?? "no panel"
            host.press(FakeHost.escape, with: context)
            #expect(host.document == document, "\(host.document)")
            #expect(!footer.contains(words.typed), "\(footer)")
        }
    }
}

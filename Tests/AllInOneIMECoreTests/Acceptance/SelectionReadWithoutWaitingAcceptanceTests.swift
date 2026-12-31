import AllInOneIMETestSupport
import Foundation
import Testing
@testable import AllInOneIMECore

@Suite(.serialized)
struct SelectionReadWithoutWaitingAcceptanceTests {
    typealias Rig = SelectionReadRig
    typealias Start = SelectionReadCommandAcceptanceTests.Start

    enum Doer: String, CaseIterable, Sendable {
        case note, link, run
    }

    final class Outside: Sendable {
        let done = Locked<[String]>(initialState: [])
        let notes = FrontContextAcceptanceTests.Notes()

        func texts(_ rig: Rig) -> [String] { done.withLock { $0 } + notes.saved.withLock { $0 } + rig.host.opened }
    }

    static let starts = Start.allCases.filter { $0 != .commandReturn }
    static let link = "https://example.com/?q="

    static func reading(_ magicKey: Rig.MagicKey = .at, told: Rig.Told = .notEmpty, chinese: Bool = false) -> (rig: Rig, outside: Outside) {
        let outside = Outside()
        let rig = Rig(magicKey, told: told, chinese: chinese) { services in
            let load = services.loadSettings
            services.loadSettings = {
                var config = load()
                config.customCommands = [CustomCommand(name: "run", type: .run, argv: ["/usr/bin/true"], ascii: false),
                                         CustomCommand(name: "link", type: .link, url: link + "{input}")]
                return config
            }
            services.noteDestination = { _ in outside.notes }
            services.runProgram = { _, input in
                outside.done.withLock { $0.append(input) }
                return AsyncThrowingStream { $0.finish() }
            }
        }
        return (rig, outside)
    }

    static func wanted(_ doer: Doer, _ text: String) -> String { doer == .link ? link + LinkTemplate.encode(text) : text }

    static func expectDoneOnce(_ doer: Doer, _ text: String, _ rig: Rig, _ outside: Outside, _ note: String,
                               sourceLocation: SourceLocation = #_sourceLocation) {
        rig.host.settle(timeout: 5) { !outside.texts(rig).isEmpty }
        rig.quiet()
        #expect(outside.texts(rig) == [wanted(doer, text)], "\(note): \(outside.texts(rig)); \(rig.shown)", sourceLocation: sourceLocation)
        #expect(rig.host.document == rig.document && rig.host.selection == rig.selection, "\(note): \(rig.host.document)", sourceLocation: sourceLocation)
    }

    static func write(_ doer: Doer, _ text: String, start: Start, in rig: Rig, sourceLocation: SourceLocation = #_sourceLocation) {
        rig.type(doer.rawValue + " ")
        #expect(rig.composer.draftCommand?.name == doer.rawValue, "\(rig.shown)", sourceLocation: sourceLocation)
        rig.type(text + (start == .space ? " " : ""))
        #expect(rig.composer.selectionPending, "typing ended the read: \(rig.shown)", sourceLocation: sourceLocation)
    }

    static func fits(_ start: Start, _ magicKey: Rig.MagicKey) -> Bool { start != .optionSpace || magicKey != .combination }

    @Test(arguments: Doer.allCases, starts)
    func withATextTypedItRunsAtOnce(doer: Doer, start: Start) async {
        await withInterfaceLanguage("en") {
            for magicKey in Rig.MagicKey.allCases where Self.fits(start, magicKey) {
                for told in Rig.Told.allCases {
                    let (rig, outside) = Self.reading(magicKey, told: told)
                    Self.write(doer, "buy milk", start: start, in: rig)
                    start.press(rig)
                    #expect(!rig.composer.selectionPending, "\(magicKey), \(told): it waits: \(rig.shown)")
                    Self.expectDoneOnce(doer, "buy milk", rig, outside, "\(magicKey), \(told)")
                    rig.host.answerFieldReads()
                    Self.expectDoneOnce(doer, "buy milk", rig, outside, "\(magicKey), \(told), the late answer")
                }
            }
        }
    }

    @Test(arguments: Doer.allCases, [Start.enter, .keypadEnter])
    func returnPutsInTheLettersStillBeingComposedAndTheNextOneRunsAtOnce(doer: Doer, start: Start) async {
        await withInterfaceLanguage("en") {
            let (rig, outside) = Self.reading(chinese: true)
            Self.write(doer, "gaiduanyidian", start: start, in: rig)
            start.press(rig)
            rig.expectStillReading("the letters go in")
            #expect(!rig.composer.engineState.isComposing && rig.composer.sentText == "gaiduanyidian", "\(rig.shown)")
            #expect(outside.texts(rig).isEmpty, "\(outside.texts(rig))")
            start.press(rig)
            Self.expectDoneOnce(doer, "gaiduanyidian", rig, outside, "\(start)")
        }
    }

    @Test(arguments: Doer.allCases, [Start.commandReturn, .optionSpace, .optionTap])
    func lettersStillBeingComposedAreIncluded(doer: Doer, start: Start) async {
        await withInterfaceLanguage("en") {
            for magicKey in Rig.MagicKey.allCases where Self.fits(start, magicKey) {
                for typed in ["gaiduanyidian", "fanyi gaiduanyidian"] {
                    let (rig, outside) = Self.reading(magicKey, chinese: true)
                    Self.write(doer, typed, start: start, in: rig)
                    #expect(rig.composer.engineState.isComposing)
                    start.press(rig)
                    Self.expectDoneOnce(doer, typed == "gaiduanyidian" ? "改短一点" : "翻译改短一点", rig, outside, "\(magicKey), \(typed)")
                }
            }
        }
    }

    @Test(arguments: Doer.allCases, [SessionEvent.blur, .pointerDown, .commit])
    func leavingTheFieldRightAfterwardsLosesNothing(doer: Doer, leaving: SessionEvent) async {
        await withInterfaceLanguage("en") {
            for start in Self.starts {
                let (rig, outside) = Self.reading(told: .untold)
                Self.write(doer, "buy milk", start: start, in: rig)
                start.press(rig)
                rig.host.send(leaving)
                rig.host.answerFieldReads()
                Self.expectDoneOnce(doer, "buy milk", rig, outside, "\(start)")
            }
        }
    }

    @Test(arguments: Doer.allCases)
    func aRepeatedReturnRunsItOnce(doer: Doer) async {
        await withInterfaceLanguage("en") {
            let (rig, outside) = Self.reading()
            Self.write(doer, "buy milk", start: .enter, in: rig)
            rig.press(FakeHost.enter)
            rig.press(Rig.repeatedReturn)
            rig.press(Rig.repeatedReturn)
            Self.expectDoneOnce(doer, "buy milk", rig, outside, "held")
        }
    }

    @Test(arguments: Doer.allCases, starts)
    func withNoTextItWaitsAndUsesTheSelection(doer: Doer, start: Start) async {
        await withInterfaceLanguage("en") {
            for magicKey in Rig.MagicKey.allCases where Self.fits(start, magicKey) {
                let (rig, outside) = Self.reading(magicKey)
                rig.type(doer.rawValue + " ")
                start.press(rig)
                rig.expectStillReading("\(magicKey)")
                #expect(outside.texts(rig).isEmpty, "\(magicKey): \(outside.texts(rig))")
                rig.host.answerFieldReads()
                Self.expectDoneOnce(doer, Rig.selected, rig, outside, "\(magicKey)")
            }
        }
    }

    @Test(arguments: Doer.allCases)
    func aTextTypedAfterAWaitingReturnRunsAtTheNextReturn(doer: Doer) async {
        await withInterfaceLanguage("en") {
            let (rig, outside) = Self.reading()
            rig.type(doer.rawValue + " ")
            rig.press(FakeHost.enter)
            rig.type("buy milk")
            rig.expectStillReading("typed on")
            #expect(outside.texts(rig).isEmpty)
            rig.press(FakeHost.enter)
            Self.expectDoneOnce(doer, "buy milk", rig, outside, "the second Return")
        }
    }

    @Test(arguments: starts, ["improve this", "translate to Dutch", "question what is it"])
    func theOtherCommandsStillWait(start: Start, typed: String) async {
        await withInterfaceLanguage("en") {
            let (rig, _) = Self.reading()
            rig.type(typed + (start == .space ? " " : ""))
            start.press(rig)
            rig.expectStillReading("\(start)")
            rig.host.answerFieldReads()
            rig.expectAskedOnce(aboutSelection: true, "\(start)")
        }
    }
}

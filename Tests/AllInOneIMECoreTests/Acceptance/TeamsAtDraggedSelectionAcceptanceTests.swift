import AllInOneIMETestSupport
import Foundation
import Testing
@testable import AllInOneIMECore

@Suite(.serialized)
struct TeamsAtDraggedSelectionAcceptanceTests {
    typealias Rig = TeamsAtDeletedTextRig
    typealias Backspace = TeamsAt.Backspace
    typealias Step = (at: TimeInterval, does: (Rig) throws -> Void)

    static let text = "one two three"
    static let word = 4..<7
    static let caretWhileTheButtonIsDown = 5

    enum Pace: CaseIterable, Sendable {
        case asInTheApp, atOnce

        func after(_ seconds: TimeInterval) -> TimeInterval { self == .asInTheApp ? seconds : seconds / 10 }
    }

    enum Leaving: CaseIterable, Sendable {
        case escape, anotherField, awayAndBackThenEscape

        func leave(_ rig: Rig) {
            switch self {
            case .escape: rig.press(FakeHost.escape)
            case .anotherField:
                rig.host.send(.blur)
                rig.host.send(.focus(FieldInfo(app: "com.example.other")))
            case .awayAndBackThenEscape:
                rig.host.send(.blur)
                TeamsAt.takeFocus(rig.typist)
                rig.press(FakeHost.escape)
            }
        }
    }

    static func rigs() throws -> [(name: String, rig: Rig)] {
        try Backspace.reads.flatMap { field in
            try Rig.MagicKey.allCases.map { key in
                let rig = try Rig(field, key, there: text)
                rig.host.accessibilityCaretOffset = nil
                return ("\(field), \(key)", rig)
            }
        }
    }

    static func play(_ steps: [Step], in rigs: [(name: String, rig: Rig)]) throws {
        let start = ProcessInfo.processInfo.systemUptime
        for step in steps {
            while ProcessInfo.processInfo.systemUptime < start + step.at { Thread.sleep(forTimeInterval: 0.005) }
            for (_, rig) in rigs { try step.does(rig) }
        }
    }

    static func buttonDown(_ rig: Rig) {
        rig.typist.rig.world.button()
        rig.host.send(.pointerDown)
    }

    static func buttonUp(_ rig: Rig) { rig.typist.rig.world.button() }

    static func buttonUpWithTheWordSelected(_ rig: Rig) {
        buttonUp(rig)
        rig.host.selection = word
    }

    static func answer(_ offset: Int?, _ rig: Rig) throws {
        let ask = try #require(rig.host.caretOffsetReads.last, "the premise: the mouse down asks where the caret is")
        rig.host.send(.caretOffset(offset, id: ask.id, focus: ask.focus))
    }

    static func drag(_ pace: Pace, answering offset: Int? = caretWhileTheButtonIsDown) -> [Step] {
        [(0, buttonDown), (pace.after(0.1), { try answer(offset, $0) }), (pace.after(0.6), buttonUpWithTheWordSelected),
         (pace.after(1.7), { _ in })]
    }

    static func expectWorksOnTheWord(_ rig: Rig, _ note: String, sourceLocation: SourceLocation = #_sourceLocation) {
        rig.pressMagicKey()
        guard rig.typist.listOpen, rig.selected == "two" else {
            Issue.record("\(note), the selection is not offered: \(rig.typist.state)", sourceLocation: sourceLocation)
            return
        }
        let sent = rig.ask("make it shorter")
        let found = ["two", "make it shorter", "three"].filter { part in sent.contains { $0.contains(part) } }
        #expect(found == ["two", "make it shorter"], "\(note): \(sent)", sourceLocation: sourceLocation)
        rig.host.settle(timeout: 10) { rig.composer.phase == .choosing }
        rig.press(FakeHost.enter)
        #expect(rig.host.document == "one OK three", "\(note): \(rig.typist.state)", sourceLocation: sourceLocation)
    }

    static func expectNotOffered(_ rig: Rig, _ note: String, sourceLocation: SourceLocation = #_sourceLocation) {
        rig.pressMagicKey()
        #expect(rig.selected == nil && !rig.composer.selectionPending, "\(note): \(rig.typist.state)", sourceLocation: sourceLocation)
        if rig.magicKey == .combination {
            #expect(rig.typist.listOpen && rig.host.document == text, "\(note): \(rig.typist.state)", sourceLocation: sourceLocation)
        }
    }

    @Test(arguments: Pace.allCases)
    func aSelectionMadeWithADragIsWorkedOn(_ pace: Pace) async throws {
        try await withInterfaceLanguage("en") {
            let rigs = try Self.rigs()
            try Self.play(Self.drag(pace), in: rigs)
            for (name, rig) in rigs { Self.expectWorksOnTheWord(rig, name) }
        }
    }

    @Test(arguments: Pace.allCases)
    func overADraggedSelectionNothingIsTypedWhenTheListIsLeft(_ pace: Pace) async throws {
        try await withInterfaceLanguage("en") {
            let ways = Leaving.allCases.flatMap { way in ["", "make it shorter"].map { (way, words: $0) } }
            let leaving = try ways.map { (way: $0.0, words: $0.words, rigs: try Self.rigs()) }
            try Self.play(Self.drag(pace), in: leaving.flatMap(\.rigs))
            for (way, words, rigs) in leaving {
                for (name, rig) in rigs {
                    let note = "\(name), \(words.debugDescription), \(way)"
                    rig.pressMagicKey()
                    rig.type(words)
                    way.leave(rig)
                    #expect(rig.host.document == Self.text && rig.host.selection == Self.word, "\(note): \(rig.typist.state)")
                    #expect(rig.typist.rig.idle && rig.model.requests.isEmpty, "\(note): \(rig.typist.state)")
                }
            }
        }
    }

    @Test(arguments: Pace.allCases)
    func aShortClickEndsTheSelectionThatIsStillTold(_ pace: Pace) async throws {
        try await withInterfaceLanguage("en") {
            let rigs = try Self.rigs()
            for (_, rig) in rigs { rig.host.selection = Self.word }
            let click: [Step] = [(0, Self.buttonDown), (0, Self.buttonUp),
                                 (pace.after(0.1), { try Self.answer(Self.caretWhileTheButtonIsDown, $0) }), (pace.after(1.7), { _ in })]
            try Self.play(click, in: rigs)
            for (name, rig) in rigs { Self.expectNotOffered(rig, name) }
        }
    }

    @Test(arguments: Pace.allCases)
    func whereTheCaretCannotBeReadTheToldSelectionCounts(_ pace: Pace) async throws {
        try await withInterfaceLanguage("en") {
            let (nothing, unanswered) = (try Self.rigs(), try Self.rigs())
            let answered = Set(nothing.map { ObjectIdentifier($0.rig.host) })
            var steps = Self.drag(pace)
            steps[1].does = { if answered.contains(ObjectIdentifier($0.host)) { try Self.answer(nil, $0) } }
            try Self.play(steps, in: nothing + unanswered)
            for (name, rig) in nothing { Self.expectWorksOnTheWord(rig, "\(name), answered with nothing") }
            for (name, rig) in unanswered { Self.expectWorksOnTheWord(rig, "\(name), not answered") }
        }
    }

    @Test(arguments: Pace.allCases)
    func aBackspaceThatDeletesTheDraggedSelectionEndsIt(_ pace: Pace) async throws {
        try await withInterfaceLanguage("en") {
            let sets = [(caretIsRead: true, rigs: try Self.rigs()), (caretIsRead: false, rigs: try Self.rigs())]
            try Self.play(Self.drag(pace), in: sets.flatMap(\.rigs))
            for (caretIsRead, rigs) in sets {
                for (name, rig) in rigs {
                    let asked = rig.host.caretOffsetReads.count
                    rig.press(Backspace.backspace)
                    try #require(rig.host.document == Self.text && rig.host.selection == Self.word, "the premise: the app goes on telling it")
                    try #require(rig.host.caretOffsetReads.count == asked + 1, "the premise: the Backspace asks where the caret is")
                    if caretIsRead { try Self.answer(Self.word.lowerBound, rig) }
                    Self.expectNotOffered(rig, "\(name), the caret is read: \(caretIsRead)")
                }
            }
        }
    }
}

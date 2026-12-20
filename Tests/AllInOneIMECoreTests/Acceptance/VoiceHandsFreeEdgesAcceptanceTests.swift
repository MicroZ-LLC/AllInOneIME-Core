import Foundation
import Testing
@testable import AllInOneIMECore
import AllInOneIMETestSupport

@Suite("Voice input: clipboard history, other keys, missed changes, the end of hands-free, both ⌃")
struct VoiceHandsFreeEdgesAcceptanceTests {

    enum Start: Sendable, CustomStringConvertible {
        case pair(VoiceRig.Pair)
        case hold

        static let all: [Start] = VoiceRig.Pair.all.map(Start.pair) + [.hold]

        var description: String {
            switch self {
            case let .pair(pair): "the pair: \(pair)"
            case .hold: "fn held"
            }
        }
    }

    @Test(arguments: Start.all, [0, 1])
    func withClipboardHistoryUpNoRecordingStartsNothingIsSaidAndReturnPutsInTheChosenRow(_ start: Start, _ down: Int) throws {
        let rig = VoiceRig()
        rig.keepClipboardHistory()
        #expect(rig.host.press(FakeHost.controlV), "⌃V went to the app")
        #expect(rig.host.session.clipboardShown, "no clipboard history: \(rig.host.outputs)")
        for _ in 0..<down { rig.host.press(FakeHost.down) }
        let before = try #require(rig.host.panel, "no panel")
        let outputs = rig.host.outputs.count
        switch start {
        case let .pair(pair): rig.tapPair(pair)
        case .hold:
            rig.pressFn()
            rig.wait(0.5)
            rig.wait(1)
            #expect(!rig.dictationStarted, "held: \(rig.host.platformActions)")
            rig.releaseFn()
        }
        rig.wait(1)
        #expect(!rig.dictationStarted && rig.host.composer.voice == .off, "\(start): \(rig.host.platformActions)")
        #expect(rig.noticesAlone(since: outputs).isEmpty && rig.notices(since: outputs).isEmpty,
                "\(start): \(rig.noticesAlone(since: outputs))")
        let after = try #require(rig.host.panel, "\(start): the panel went")
        #expect(rig.host.session.clipboardShown, "\(start): clipboard history went")
        #expect(VoicePanelMarkAcceptanceTests.strings(in: after) == VoicePanelMarkAcceptanceTests.strings(in: before),
                "\(start): \(after)")
        #expect(rig.host.press(FakeHost.enter), "\(start): ⏎ went to the app")
        #expect(rig.host.document == VoiceRig.history[down], "\(start): \(rig.host.document)")
    }

    @Test(arguments: VoiceRig.Recording.allCases)
    func controlVCancelsPutsInWhatWasHeardIsTakenAndOpensClipboardHistory(_ recording: VoiceRig.Recording) throws {
        let rig = VoiceRig()
        rig.keepClipboardHistory()
        let id = try rig.record(recording)
        let start = rig.host.outputs.count
        #expect(rig.host.press(FakeHost.controlV), "\(recording): ⌃V went to the app")
        let cancel = rig.told(.cancelVoice(id: id), since: start), put = rig.putIn("hello world", since: start)
        #expect(cancel != nil && put != nil && (cancel ?? .max) < (put ?? .min),
                "\(recording): cancel \(String(describing: cancel)), put in \(String(describing: put))")
        #expect(rig.host.document == "hello world" && rig.host.composer.voice == .off, "\(recording): \(rig.host.document)")
        #expect(rig.host.session.clipboardShown, "\(recording): no clipboard history: \(rig.host.outputs.dropFirst(start))")
        #expect(rig.host.panel?.rows.map(\.text) == VoiceRig.history, "\(recording): \(rig.host.panel.map { "\($0.rows)" } ?? "none")")
        rig.host.send(.voice(.finished("hello world and more", id: id)))
        #expect(rig.host.document == "hello world", "\(recording): \(rig.host.document)")
        #expect(rig.host.session.clipboardShown && rig.host.composer.voice == .off)
        #expect(rig.host.press(FakeHost.enter) && rig.host.document == "hello world" + VoiceRig.history[0],
                "\(recording): \(rig.host.document)")
    }

    enum OtherKey: String, CaseIterable, Sendable {
        case letter, space, tab, left, down, backspace, digit, at, controlV, commandV

        var event: KeyEvent {
            switch self {
            case .letter: KeyEvent(keyCode: 0x2D, characters: "n")
            case .space: FakeHost.space
            case .tab: FakeHost.tab
            case .left: KeyEvent(keyCode: VirtualKey.left, characters: "\u{F702}")
            case .down: FakeHost.down
            case .backspace: KeyEvent(keyCode: VirtualKey.delete, characters: "\u{7F}")
            case .digit: KeyEvent(keyCode: 0x12, characters: "1")
            case .at: FakeHost.at
            case .controlV: FakeHost.controlV
            case .commandV: KeyEvent(keyCode: 0x09, characters: "v", charactersIgnoringModifiers: "v", modifiers: .command)
            }
        }
    }

    struct Seen: Equatable, CustomStringConvertible {
        var taken: Bool
        var document: String
        var preedit: String
        var rows: [String]
        var clipboardShown: Bool
        var draft: String
        var recording: Bool

        init(_ rig: VoiceRig, taken: Bool) {
            (self.taken, document, preedit) = (taken, rig.host.document, rig.host.preedit)
            rows = rig.host.panel?.rows.map(\.text) ?? []
            (clipboardShown, draft) = (rig.host.session.clipboardShown, rig.host.composer.draft)
            recording = rig.host.composer.voice != .off
        }

        var description: String {
            "taken \(taken), field \"\(document)\", typing \"\(preedit)\", rows \(rows), history \(clipboardShown), "
                + "draft \"\(draft)\", recording \(recording)"
        }
    }

    @Test(arguments: VoiceRig.Recording.allCases, OtherKey.allCases)
    func anyOtherKeyIsHandledAsWithNothingRecordingOnceTheWordsAreIn(_ recording: VoiceRig.Recording,
                                                                     _ key: OtherKey) throws {
        let idle = VoiceRig()
        idle.keepClipboardHistory()
        let done = try idle.record(.holdReleased)
        idle.host.send(.voice(.finished("hello world", id: done)))
        #expect(idle.host.document == "hello world" && idle.host.composer.voice == .off, "\(idle.host.document)")
        let expected = Seen(idle, taken: idle.host.press(key.event))
        let rig = VoiceRig()
        rig.keepClipboardHistory()
        let id = try rig.record(recording)
        let start = rig.host.outputs.count
        let seen = Seen(rig, taken: rig.host.press(key.event))
        #expect(seen == expected, "\(recording), \(key): \(seen)\n    with nothing recording: \(expected)")
        let cancel = rig.told(.cancelVoice(id: id), since: start), put = rig.putIn("hello world", since: start)
        #expect(cancel != nil && put != nil && (cancel ?? .max) < (put ?? .min),
                "\(recording), \(key): cancel \(String(describing: cancel)), put in \(String(describing: put))")
        rig.host.send(.voice(.finished("hello world and more", id: id)))
        #expect(Seen(rig, taken: seen.taken) == seen, "\(recording), \(key): \(Seen(rig, taken: seen.taken))")
    }
}

extension VoiceHandsFreeEdgesAcceptanceTests {
    enum Missed: String, CaseIterable, Sendable {
        case toldTheComposer
        case otherAppActivated
        case fieldLeftAndBack
    }

    @Test(arguments: Missed.allCases, VoiceRig.Pair.all)
    func afterMissedChangesATapOfThePairIsTimedFromItsOwnFirstPress(_ missed: Missed, _ pair: VoiceRig.Pair) {
        let rig = VoiceRig()
        rig.pressFn()
        switch missed {
        case .toldTheComposer: rig.host.composer.modifierChangesMissed()
        case .otherAppActivated: _ = rig.host.session.otherAppActivated()
        case .fieldLeftAndBack:
            rig.host.send(.blur)
            rig.host.focus()
        }
        rig.world.held = []
        rig.wait(100)
        #expect(!rig.dictationStarted, "\(missed): the forgotten press started a hold: \(rig.host.platformActions)")
        rig.world.keyPressedAt = rig.world.now - 5
        rig.pressPair(pair, apart: 0.02)
        rig.wait(0.08)
        rig.releaseFirst(pair)
        #expect(rig.starts == 1 && rig.host.composer.listensHandsFree, "\(missed), \(pair): \(rig.host.platformActions)")
        rig.releaseSecond(pair)
        #expect(rig.starts == 1 && !rig.dictationEnded, "\(missed), \(pair): \(rig.host.platformActions)")
    }
}

extension VoiceHandsFreeEdgesAcceptanceTests {
    enum End: String, CaseIterable, Sendable {
        case tappedAgainThenFinalText, escape, escapeOnceStopped, click, otherKey, focusLeftAndBack, userAway
    }

    @Test(arguments: End.allCases)
    func onceAHandsFreeRecordingEndsTheComposerIsNoLongerHandsFree(_ end: End) throws {
        let rig = VoiceRig(ui: "en")
        let id = try rig.record(.handsFree)
        switch end {
        case .tappedAgainThenFinalText:
            rig.tapPair()
            rig.host.send(.voice(.finished("hello world", id: id)))
        case .escape: rig.host.press(FakeHost.escape)
        case .escapeOnceStopped:
            rig.tapPair()
            rig.host.press(FakeHost.escape)
        case .click: rig.host.send(.pointerDown)
        case .otherKey: rig.host.press(KeyEvent(keyCode: VirtualKey.left, characters: "\u{F702}"))
        case .focusLeftAndBack:
            rig.host.send(.blur)
            rig.host.focus()
        case .userAway: rig.host.userAway()
        }
        #expect(rig.host.composer.voice == .off, "\(end): \(rig.host.composer.voice)")
        #expect(!rig.host.composer.listensHandsFree && !rig.host.composer.voiceKeys.handsFree, "\(end): still hands-free")
        let next = try rig.listen()
        #expect(next != id && !rig.host.composer.listensHandsFree, "\(end): \(rig.host.composer.voice)")
        #expect(rig.host.panel?.footer == "Release fn to stop · Esc cancel", "\(end): \(rig.host.panel?.footer ?? "none")")
        rig.releaseFn()
        let stopped = rig.host.platformActions.contains { $0 == .stopVoice(id: next) }
        #expect(stopped && rig.host.composer.voice == .finishing(id: next, text: ""), "\(end): \(rig.host.platformActions)")
    }
}

extension VoiceHandsFreeEdgesAcceptanceTests {
    struct Chord: Sendable, CustomStringConvertible {
        enum Part: String, Sendable { case fn, leftControl, rightControl }

        var down: [Part]
        var up: [Part]

        private static let orders: [[Part]] = [
            [.fn, .leftControl, .rightControl], [.fn, .rightControl, .leftControl], [.leftControl, .rightControl, .fn],
            [.rightControl, .leftControl, .fn], [.leftControl, .fn, .rightControl], [.rightControl, .fn, .leftControl],
        ]
        private static let ups: [[Part]] = [
            [.fn, .leftControl, .rightControl], [.rightControl, .fn, .leftControl], [.leftControl, .rightControl, .fn],
        ]

        static let all: [Chord] = orders.flatMap { down in ups.map { Chord(down: down, up: $0) } }

        var description: String {
            "down " + down.map(\.rawValue).joined(separator: ", ") + "; up " + up.map(\.rawValue).joined(separator: ", ")
        }

        func play(on rig: VoiceRig, holding seconds: TimeInterval = 0.1) {
            for part in down {
                switch part {
                case .fn: rig.pressFn()
                case .leftControl: rig.press(.left, .control)
                case .rightControl: rig.press(.right, .control)
                }
                rig.wait(0.02)
            }
            rig.wait(seconds)
            for part in up {
                switch part {
                case .fn: rig.releaseFn()
                case .leftControl: rig.release(.left, .control)
                case .rightControl: rig.release(.right, .control)
                }
                rig.wait(0.02)
            }
        }
    }

    @Test(arguments: Chord.all)
    func fnWithBothControlsStartsNothing(_ chord: Chord) {
        let rig = VoiceRig()
        chord.play(on: rig)
        rig.wait(1)
        #expect(!rig.dictationStarted && rig.host.composer.voice == .off, "\(chord): \(rig.host.platformActions)")
        #expect(!rig.host.composer.listensHandsFree)
    }

    @Test(arguments: Chord.all)
    func duringHandsFreeFnWithBothControlsStopsNothing(_ chord: Chord) throws {
        let rig = VoiceRig()
        let id = try rig.record(.handsFree)
        chord.play(on: rig)
        rig.wait(1)
        #expect(!rig.dictationEnded && rig.starts == 1, "\(chord): \(rig.host.platformActions)")
        #expect(rig.host.composer.voice == .listening(id: id, text: "hello world") && rig.host.composer.listensHandsFree,
                "\(chord): \(rig.host.composer.voice)")
        rig.tapPair()
        #expect(rig.stops == 1 && rig.cancels == 0, "\(chord): \(rig.host.platformActions)")
    }
}

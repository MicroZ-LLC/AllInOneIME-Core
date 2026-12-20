import Foundation
import Testing
@testable import AllInOneIMECore
import AllInOneIMETestSupport

@Suite(.serialized)
struct VoiceHandsFreeReviewTests {
    typealias Rig = VoicePairTests.Rig

    func voiceOn<T>(_ body: () throws -> T) async rethrows -> T {
        try await Features.$voiceInputInTests.withValue(true) { try await withInterfaceLanguage("en") { try body() } }
    }

    func withHistory(_ rig: Rig) -> Rig {
        let now = Date(timeIntervalSince1970: 1_800_000_000)
        rig.host.clipboardNow = now
        rig.host.clipboardHistory = ["gamma", "beta", "alpha"].enumerated().map {
            ClipboardHistoryItem(text: $1, copiedAt: now - 300 - Double($0) * 60)
        }
        rig.host.clipboard = .text("gamma")
        rig.host.keepClipboardHistory()
        return rig
    }

    @Test func withClipboardHistoryUpThePairAndTheHoldStartNothing() async throws {
        await voiceOn {
            let rig = withHistory(Rig())
            #expect(rig.host.press(FakeHost.controlV) && rig.host.session.clipboardShown, "no history: \(rig.host.outputs)")
            rig.tapPair()
            rig.wait(1)
            #expect(rig.starts.isEmpty && rig.host.composer.voice == .off, "the tap started: \(rig.host.platformActions)")
            rig.fn(true)
            rig.wait(1)
            rig.fn(false)
            #expect(rig.starts.isEmpty && rig.host.composer.voice == .off, "the hold started: \(rig.host.platformActions)")
            #expect(rig.host.session.clipboardShown && rig.notices.isEmpty, "\(rig.notices)")
            #expect(rig.host.press(FakeHost.enter) && rig.host.document == "gamma", "\(rig.host.document)")
        }
    }

    enum Recording: String, CaseIterable, Sendable {
        case handsFree, handsFreeStopped, holdReleased
    }

    @Test(arguments: Recording.allCases)
    func controlVPutsTheWordsInThenOpensClipboardHistory(_ recording: Recording) async throws {
        try await voiceOn {
            let rig = withHistory(Rig())
            let id: Int
            switch recording {
            case .handsFree, .handsFreeStopped:
                id = try rig.handsFree()
                if recording == .handsFreeStopped { rig.tapPair() }
            case .holdReleased:
                rig.fn(true)
                rig.wait(1)
                id = try #require(rig.starts.last, "no hold: \(rig.host.platformActions)")
                rig.host.send(.voice(.text("hello world", id: id)))
                rig.fn(false)
            }
            #expect(rig.host.press(FakeHost.controlV), "⌃V went to the app")
            #expect(rig.host.document == "hello world" && rig.host.composer.voice == .off, "\(rig.host.document)")
            #expect(rig.host.session.clipboardShown, "no clipboard history: \(rig.host.platformActions)")
            rig.host.send(.voice(.finished("hello world again", id: id)))
            #expect(rig.host.press(FakeHost.enter) && rig.host.document == "hello worldgamma", "\(rig.host.document)")
        }
    }

    @Test func theOldPressIsForgottenWhenChangesWereMissed() {
        let composer = Composer(engine: FakeEngine(), voiceEnabled: true, actionKey: .enter)
        composer.keyPressedWithin = { $0 > 5 }
        _ = composer.handleFlagsChanged(key: .function, modifiers: .function, timestamp: 100)
        composer.modifierChangesMissed()
        let control: Modifiers = [.control, .leftControl]
        _ = composer.handleFlagsChanged(key: .modifier(.control, .left), modifiers: control, timestamp: 200)
        _ = composer.handleFlagsChanged(key: .function, modifiers: control.union(.function), timestamp: 200.05)
        let effects = composer.handleFlagsChanged(key: .function, modifiers: control, timestamp: 200.1)
        #expect(effects.contains { if case .startVoice = $0 { true } else { false } }, "\(effects)")
        #expect(composer.listensHandsFree, "\(composer.voice)")
    }

    @Test func aTapWhileTheLastIsRecognizedPutsItsWordsInAndStartsANewOne() async throws {
        try await voiceOn {
            let rig = Rig()
            let first = try rig.handsFree()
            rig.tapPair()
            #expect(rig.host.composer.voice == .finishing(id: first, text: "hello world"))
            rig.tapPair()
            #expect(rig.host.document == "hello world" && rig.cancels == [first], "\(rig.host.document) \(rig.host.platformActions)")
            let second = try #require(rig.starts.last)
            #expect(second != first && rig.host.composer.listensHandsFree, "\(rig.host.platformActions)")
            rig.host.send(.voice(.finished("hello world, again", id: first)))
            #expect(rig.host.document == "hello world", "\(rig.host.document)")
            rig.host.send(.voice(.text("and more", id: second)))
            rig.tapPair()
            rig.host.send(.voice(.finished("and more", id: second)))
            #expect(rig.host.document == "hello worldand more" && rig.host.composer.voice == .off, "\(rig.host.document)")
        }
    }

    @Test func aHoldWhileTheLastIsRecognizedPutsItsWordsInAndStartsANewOne() async throws {
        try await voiceOn {
            let rig = Rig()
            let first = try rig.handsFree()
            rig.tapPair()
            rig.fn(true)
            rig.wait(1)
            #expect(rig.host.document == "hello world" && rig.cancels == [first], "\(rig.host.document) \(rig.host.platformActions)")
            let second = try #require(rig.starts.last)
            #expect(second != first && rig.host.composer.voice == .listening(id: second, text: ""), "\(rig.host.platformActions)")
            #expect(!rig.host.composer.listensHandsFree)
            rig.fn(false)
            #expect(rig.stops.last == second, "\(rig.host.platformActions)")
        }
    }

    @Test(arguments: [false, true], [0, 2])
    func withTheOneAtListUpTheRecordingTakesTheHighlightedCommand(_ handsFree: Bool, _ down: Int) async throws {
        try await voiceOn {
            let rig = Rig()
            rig.host.press(FakeHost.at)
            for _ in 0..<down { rig.host.press(FakeHost.down) }
            let rows = rig.host.composer.oneAtRows, highlighted = rig.host.composer.oneAtHighlighted
            guard case let .command(command) = rows[highlighted] else {
                Issue.record("the row highlighted is no command: \(rows[highlighted])")
                return
            }
            if handsFree {
                _ = try rig.handsFree()
            } else {
                rig.fn(true)
                rig.wait(1)
            }
            let id = try #require(rig.starts.last, "no recording: \(rig.host.platformActions)")
            #expect(rig.host.composer.draftCommand?.name == command.name, "highlighted \(command.name), took \(rig.host.composer.draft)")
            rig.host.press(FakeHost.enter)
            #expect(rig.stops == [id] && rig.host.composer.actsAfterVoice && !rig.host.composer.voice.isListening,
                    "\(rig.host.platformActions)")
        }
    }

    @Test(arguments: [false, true])
    func awayFromTheMacARecordingIsCancelledAndNothingGoesIn(_ handsFree: Bool) async throws {
        try await voiceOn {
            let rig = Rig()
            let id: Int
            if handsFree {
                id = try rig.handsFree()
            } else {
                rig.fn(true)
                rig.wait(1)
                id = try #require(rig.starts.last, "no hold: \(rig.host.platformActions)")
                rig.host.send(.voice(.text("hello world", id: id)))
            }
            rig.host.userAway()
            #expect(rig.cancels == [id] && rig.host.composer.voice == .off, "\(rig.host.platformActions)")
            rig.fn(false)
            rig.host.send(.voice(.finished("hello world", id: id)))
            #expect(rig.stops.isEmpty && rig.host.document.isEmpty && rig.host.composer.draft.isEmpty, "\(rig.host.document)")
            let before = rig.host.platformActions.count
            rig.host.userAway()
            #expect(rig.host.platformActions.count == before)
        }
    }

    @Test(arguments: ["stop", "escape", "click"])
    func theHandsFreeMarkGoesWithTheRecording(_ end: String) async throws {
        try await voiceOn {
            let rig = Rig()
            let id = try rig.handsFree()
            switch end {
            case "stop":
                rig.tapPair()
                rig.host.send(.voice(.finished("hello world", id: id)))
            case "escape": rig.host.press(FakeHost.escape)
            default: rig.host.send(.pointerDown)
            }
            #expect(rig.host.composer.voice == .off && !rig.host.composer.voiceKeys.handsFree)
        }
    }

    @Test(arguments: [false, true])
    func fnWithBothControlsTogglesNothing(_ rightFirst: Bool) async throws {
        try await voiceOn {
            let rig = Rig()
            let (first, second): (Key.Side, Key.Side) = rightFirst ? (.right, .left) : (.left, .right)
            rig.fn(true)
            rig.control(true, first)
            rig.control(true, second)
            rig.wait(0.1)
            rig.fn(false)
            rig.control(false, first)
            rig.control(false, second)
            rig.wait(1)
            #expect(rig.starts.isEmpty && rig.host.composer.voice == .off, "\(rig.host.platformActions)")
            let id = try rig.handsFree()
            rig.fn(true)
            rig.control(true, first)
            rig.control(true, second)
            rig.wait(0.1)
            rig.control(false, second)
            rig.fn(false)
            rig.control(false, first)
            #expect(rig.stops.isEmpty && rig.host.composer.voice == .listening(id: id, text: "hello world"), "\(rig.host.platformActions)")
        }
    }
}

@Suite(.serialized, SuggestionsOneAtATime())
struct VoiceOverSuggestionsTests {
    @Test(arguments: [false, true])
    func inCodeTheWordHeldGoesInFirstAndItsRowsTakeNoKey(_ handsFree: Bool) async throws {
        try await Features.$voiceInputInTests.withValue(true) {
            try await withInterfaceLanguage("en") {
                let world = try CodeWordTests.coding()
                world.config.voiceInput = true
                let held = Locked<Bool>(initialState: false)
                let field = world.codeField { services in
                    services.voiceSupported = { true }
                    services.isVoiceKeyHeld = { held.withLock { $0 } }
                }
                field.type("de")
                #expect(field.settle { !field.rows.isEmpty }, "no rows: \(field)")
                let host = field.host, now = world.clock.now.timeIntervalSinceReferenceDate
                if handsFree {
                    let control: Modifiers = [.control, .leftControl]
                    host.modifiers(ModifierChange(key: .function, modifiers: .function, timestamp: now))
                    host.modifiers(ModifierChange(key: .modifier(.control, .left), modifiers: control.union(.function), timestamp: now))
                    host.modifiers(ModifierChange(key: .function, modifiers: control, timestamp: now))
                    host.modifiers(ModifierChange(key: .modifier(.control, .left), modifiers: [], timestamp: now))
                } else {
                    held.withLock { $0 = true }
                    host.modifiers(ModifierChange(key: .function, modifiers: .function, timestamp: now - 1))
                    host.fireTimers()
                }
                let id = try #require(host.composer.voice.id, "no recording: \(host.platformActions)")
                host.send(.voice(.text("hello", id: id)))
                #expect(host.document == "de" && host.panel?.footer.contains(handsFree ? "fn ⌃" : "Release fn") == true,
                        "\(host.document) \(host.panel?.footer ?? "-")")
                host.press(FakeHost.down)
                #expect(host.composer.voice == .off && host.document == (handsFree ? "dehello" : "de"), "\(host.document) \(host.composer.voice)")
                #expect(field.rows.isEmpty && host.panel?.rows.isEmpty != false, "rows for the old word: \(field.rows.map(\.text))")
            }
        }
    }
}

import Foundation
import Testing
@testable import AllInOneIMECore
import AllInOneIMETestSupport

enum VoiceStart: String, CaseIterable, Sendable {
    case hold, pair
}

@Suite("Voice input: a recording started over the last one, or over the one-@ list")
struct VoiceRecordingStartsAcceptanceTests {

    @Test(arguments: VoiceStart.allCases)
    func startingAgainWhileTheLastWaitsForItsFinalTextPutsItsWordsInAndStartsANewOne(_ again: VoiceStart) throws {
        let rig = VoiceRig()
        let first = try rig.record(.handsFreeStopped)
        #expect(rig.stops == 1 && rig.cancels == 0, "\(rig.host.platformActions)")
        let start = rig.host.outputs.count
        switch again {
        case .pair: rig.tapPair()
        case .hold:
            rig.pressFn()
            rig.wait(0.45)
        }
        let second = try #require(rig.dictation, "no recording: \(rig.host.platformActions)")
        #expect(second != first && rig.starts == 2, "\(again): \(rig.host.platformActions)")
        #expect(rig.host.document == "hello world", "\(again): \(rig.host.document)")
        let cancel = rig.told(.cancelVoice(id: first), since: start), put = rig.putIn("hello world", since: start)
        let started = rig.host.outputs.indices.dropFirst(start).first { index in
            if case let .platform(.startVoice(id, _)) = rig.host.outputs[index] { id == second } else { false }
        }
        #expect(cancel != nil && put != nil && started != nil, "\(again): \(rig.host.outputs.dropFirst(start))")
        #expect((cancel ?? .max) < (started ?? .min) && (put ?? .max) < (started ?? .min),
                "\(again): cancel \(String(describing: cancel)), put in \(String(describing: put)), start \(String(describing: started))")
        #expect(rig.host.composer.voice == .listening(id: second, text: ""), "\(again): \(rig.host.composer.voice)")
        #expect(rig.host.composer.listensHandsFree == (again == .pair), "\(again): hands-free \(rig.host.composer.listensHandsFree)")
        rig.host.send(.voice(.finished("hello world and more", id: first)))
        #expect(rig.host.document == "hello world", "\(again): \(rig.host.document)")
        #expect(rig.host.composer.voice == .listening(id: second, text: ""), "\(again): \(rig.host.composer.voice)")
        rig.host.send(.voice(.text("again", id: second)))
        switch again {
        case .pair: rig.tapPair()
        case .hold:
            rig.wait(0.5)
            rig.releaseFn()
        }
        #expect(rig.stops == 2 && rig.host.platformActions.contains(.stopVoice(id: second)), "\(again): \(rig.host.platformActions)")
        rig.host.send(.voice(.finished("again", id: second)))
        let document = rig.host.document
        #expect(document.hasPrefix("hello world") && document.hasSuffix("again")
                    && document.dropFirst(11).dropLast(5).allSatisfy(\.isWhitespace), "\(again): \(document)")
        #expect(rig.host.composer.voice == .off && rig.cancels == 1, "\(again): \(rig.host.platformActions)")
    }

    @Test(arguments: VoiceStart.allCases, [0, 1])
    func withTheOneAtListUpARecordingPicksTheHighlightedCommandAndReturnRunsItOnceRecognized(_ start: VoiceStart,
                                                                                            _ down: Int) async throws {
        let rig = VoiceRig()
        rig.host.press(FakeHost.at)
        #expect(rig.host.composer.oneAt != nil, "no one-@ list: \(rig.host.composer.draft)")
        for _ in 0..<down { rig.host.press(FakeHost.down) }
        let rows = rig.host.composer.oneAtRows
        #expect(rig.host.composer.oneAtHighlighted == down, "\(rig.host.composer.oneAtHighlighted)")
        let row = try #require(rows.indices.contains(down) ? rows[down] : nil, "\(rows)")
        guard case let .command(command) = row else {
            Issue.record("row \(down) is no command: \(row)")
            return
        }
        let id = try start == .hold ? rig.listen() : rig.listenHandsFree()
        #expect(rig.host.composer.oneAt == nil, "\(start), row \(down): the list stayed: \(rig.host.composer.oneAtRows)")
        #expect(rig.host.composer.draftCommand?.name == command.name,
                "\(start): highlighted @\(command.name), took \(rig.host.composer.draft)")
        rig.host.send(.voice(.text("hello world", id: id)))
        rig.host.press(FakeHost.enter)
        #expect(rig.stops == 1 && rig.cancels == 0, "\(start): \(rig.host.platformActions)")
        #expect(rig.host.composer.actsAfterVoice, "\(start): not set to run once recognized")
        if start == .hold {
            rig.wait(0.2)
            rig.releaseFn()
        }
        #expect(rig.stops == 1, "\(start): stopped again: \(rig.host.platformActions)")
        #expect(rig.host.composer.activeCommand == nil, "\(start): ran \(String(describing: rig.host.composer.activeCommand))")
        #expect(rig.model.requests.isEmpty && rig.host.opened.isEmpty && rig.host.document.isEmpty,
                "\(start): \(rig.model.requests.count) asked, opened \(rig.host.opened), field \(rig.host.document)")
        rig.host.send(.voice(.finished("hello world", id: id)))
        let asks = command == .improve
        #expect(await rig.host.settled { rig.host.composer.activeCommand != nil && (!asks || !rig.model.requests.isEmpty) })
        #expect(rig.host.composer.activeCommand?.name == command.name,
                "\(start): ran \(String(describing: rig.host.composer.activeCommand)), not @\(command.name)")
        if asks { #expect(await rig.host.settled { rig.host.composer.phase == .choosing }, "no final answer") }
        await rig.host.settled(within: 0.3) { rig.model.requests.count > 1 }
        let asked = rig.model.requests.map(PasswordFieldRig.requestText)
        #expect(asked.count == (asks ? 1 : asked.count) && asked.count <= 1 && asked.allSatisfy { $0.contains("hello world") },
                "\(start), @\(command.name): \(asked)")
        #expect(rig.stops == 1, "\(start): \(rig.host.platformActions)")
    }
}

struct VoiceCodeField {
    let field: SuggestionsField
    let held: Locked<Bool>

    init() throws {
        let world = SuggestionsWorld()
        world.addCode("python", packs: [try SuggestionsCodingAcceptanceTests.pack("python")])
        world.config.voiceInput = true
        let held = Locked<Bool>(initialState: false)
        field = world.codeField { services in
            services.voiceSupported = { true }
            services.isVoiceKeyHeld = { held.withLock { $0 } }
        }
        self.held = held
    }

    var host: FakeHost { field.host }

    func fn(_ down: Bool) {
        held.withLock { $0 = down }
        host.modifiers(ModifierChange(key: .function, modifiers: down ? .function : [], timestamp: field.world.clock.timestamp))
    }

    func begin(_ start: VoiceStart) {
        switch start {
        case .hold:
            fn(true)
            field.pause(0.5)
        case .pair:
            let control: Modifiers = [.control, .leftControl], clock = field.world.clock
            fn(true)
            clock.advance(0.02)
            host.modifiers(ModifierChange(key: .modifier(.control, .left), modifiers: control.union(.function), timestamp: clock.timestamp))
            clock.advance(0.1)
            fn(false)
            host.modifiers(ModifierChange(key: .modifier(.control, .left), modifiers: [], timestamp: clock.timestamp))
        }
    }

    func rowsTookAKey(since start: Int) -> Bool {
        host.outputs.dropFirst(start).contains { $0 == .rowsTookKey || $0 == .rowByKey }
    }
}

@Suite("Voice input: a recording started over Code's word and its rows", .serialized, SuggestionsOneAtATime())
struct VoiceOverCodeRowsAcceptanceTests {
    @Test(arguments: VoiceStart.allCases)
    func startingARecordingPutsTheWordInAsTypedAndItsRowsGo(_ start: VoiceStart) async throws {
        try await withInterfaceLanguage("en") {
            let code = try VoiceCodeField()
            code.field.type("de")
            #expect(code.field.settle { !code.field.rows.isEmpty }, "no rows for \"de\": \(code.field.footer)")
            #expect(code.host.preedit == "de" && code.host.document.isEmpty, "\(code.host.preedit) \(code.host.document)")
            let outputs = code.host.outputs.count
            code.begin(start)
            let id = try #require(code.host.composer.voice.id, "\(start): no recording: \(code.host.platformActions)")
            #expect(code.host.document == "de", "\(start): \(code.host.document)")
            let put = code.host.outputs.indices.dropFirst(outputs).first { code.host.outputs[$0] == .commit("de") }
            let started = code.host.outputs.indices.dropFirst(outputs).first {
                if case .platform(.startVoice) = code.host.outputs[$0] { true } else { false }
            }
            #expect(put != nil && (put ?? .max) < (started ?? .min), "\(start): \(code.host.outputs.dropFirst(outputs))")
            code.host.send(.voice(.text("hello", id: id)))
            code.host.settle(timeout: 0.3) { false }
            let footer = start == .hold ? "Release fn to stop · Esc cancel" : "Press fn ⌃ again to stop · Esc cancel"
            let panel = try #require(code.host.panel, "\(start): no panel")
            #expect(panel.footer == footer && panel.rows.isEmpty, "\(start): \(panel.footer), rows \(panel.rows.map(\.text))")
            #expect(panel.statusIcon == .listening, "\(start): \(panel)")
            let beforeDown = code.host.outputs.count
            code.host.press(FakeHost.down)
            #expect(!code.rowsTookAKey(since: beforeDown), "\(start): the rows took ↓")
            #expect(code.host.composer.voice == .off, "\(start): \(code.host.composer.voice)")
            #expect(code.host.platformActions.contains(.cancelVoice(id: id)), "\(start): \(code.host.platformActions)")
            #expect(!code.host.platformActions.contains(.stopVoice(id: id)), "\(start): \(code.host.platformActions)")
            #expect(code.host.document == (start == .hold ? "de" : "dehello"), "\(start): \(code.host.document)")
            if start == .hold { code.fn(false) }
            code.field.idle(0.5)
            #expect(code.field.rows.isEmpty, "\(start): rows for the old word: \(code.field.rows.map(\.text))")
            #expect(code.host.document == (start == .hold ? "de" : "dehello"), "\(start): \(code.host.document)")
        }
    }
}

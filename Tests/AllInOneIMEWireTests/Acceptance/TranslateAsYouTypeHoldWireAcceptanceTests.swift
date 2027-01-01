@testable import AllInOneIMECore
@testable import AllInOneIMEWire
import Foundation
import Testing

private final class ShiftField {
    static let hint = "shift held: hint", toggle = "shift held: toggle", ended = "shift hold ended"
    static let mode = TranslateMode.Session(target: .english)

    let client = ComposerSessionTests.Client()
    private(set) var panelUp = false

    init() { client.engine.host.timers = client.engine.clock }

    var host: TestHost { client.engine.host }
    var told: [String] { host.performed.filter { $0 == Self.hint || $0 == Self.toggle } }

    func session() throws -> ComposerSession {
        if host.sessions[1] == nil {
            note(client.type("@"))
            escape()
        }
        return try #require(host.sessions[1])
    }

    func shift(down: Bool, with others: Modifiers = []) {
        let key = WireKey(vk: 0x10, scan: 0x2A, text: "", modifiers: down ? others.union([.shift, .leftShift]) : others)
        let frame = KeyFrame(sid: 1, t: client.t, key: key)
        send(down ? .keyDown(frame) : .keyUp(frame))
    }

    func repeatShift() {
        let key = WireKey(vk: 0x10, scan: 0x2A, text: "", isRepeat: true, modifiers: [.shift, .leftShift])
        send(.keyDown(KeyFrame(sid: 1, t: client.t, key: key)))
    }

    func pass(_ seconds: Double, repeating: Bool = false) {
        for _ in 0..<Int((seconds / 0.05).rounded()) {
            client.t += 50
            client.engine.clock.advance(by: 0.05)
            client.engine.runUntilIdle()
            takePushes()
            if repeating { repeatShift() }
        }
    }

    func send(_ message: ClientMessage) {
        client.send(message).forEach { note($0) }
    }

    func escape() { note(client.press(vk: 0x1B, scan: 0x01, text: "\u{1B}")) }

    func type(_ text: String) { note(client.type(text)) }

    func turnMode(on: Bool) throws {
        let mode = on ? Self.mode : nil
        let session = try session()
        host.translating = mode
        session.feed { $0.setTranslateMode(mode) }
        client.engine.runUntilIdle()
        takePushes()
    }

    private func takePushes() {
        for data in client.engine.takePushes(for: client.connection) {
            do { note(try WireJSON.decode(EngineFrame.self, from: data).message) } catch { Issue.record("\(error)") }
        }
    }

    private func note(_ message: EngineMessage) {
        switch message {
        case let .result(_, _, outputs), let .apply(_, _, outputs): note(outputs)
        default: break
        }
    }

    private func note(_ outputs: [Output]) {
        for case let .panel(shown) in outputs { panelUp = shown }
    }
}

struct TranslateAsYouTypeHoldWireAcceptanceTests {
    enum Ending: CaseIterable { case anotherKey, lettingGo, leavingTheField }

    @Test(arguments: [false, true])
    func aHoldHintsAtOneSecondAndTogglesOnceAtTwo(repeating: Bool) {
        let field = ShiftField()
        for hold in 1...2 {
            let before = field.told
            field.shift(down: true)
            field.pass(0.9, repeating: repeating)
            #expect(field.told == before, "hold \(hold): nothing before 1 s")
            field.pass(0.2, repeating: repeating)
            #expect(field.told == before + [ShiftField.hint], "hold \(hold): the hint")
            field.pass(0.8, repeating: repeating)
            #expect(field.told == before + [ShiftField.hint], "hold \(hold): not before 2 s")
            field.pass(0.2, repeating: repeating)
            #expect(field.told == before + [ShiftField.hint, ShiftField.toggle], "hold \(hold): toggled")
            field.pass(5, repeating: repeating)
            field.shift(down: false)
            field.pass(3)
            #expect(field.told == before + [ShiftField.hint, ShiftField.toggle], "hold \(hold): once")
        }
    }

    @Test(arguments: Ending.allCases, [0.5, 1.5])
    func endedBeforeTwoSecondsNothingToggles(_ ending: Ending, after seconds: Double) {
        let field = ShiftField()
        field.shift(down: true)
        field.pass(seconds)
        let hinted = seconds > 1 ? [ShiftField.hint] : []
        #expect(field.told == hinted, "the premise")
        switch ending {
        case .anotherKey: field.type("A")
        case .lettingGo: field.shift(down: false)
        case .leavingTheField: field.send(.blur(sid: 1))
        }
        field.pass(4)
        #expect(field.told == hinted, "\(field.told)")
        if !hinted.isEmpty { #expect(field.host.performed.contains(ShiftField.ended), "the hint goes") }
    }

    @Test func withAnotherModifierItIsNoHold() {
        let field = ShiftField()
        field.shift(down: true, with: [.control, .leftControl])
        field.pass(3)
        #expect(field.told.isEmpty, "\(field.told)")
    }

    @Test func aTapSwitchesTheInputLanguageAndAHoldDoesNot() throws {
        let field = ShiftField(), composer = try field.session().composer
        composer.inputLanguages = [.english, .french]
        #expect(composer.input == .language(.english), "the premise")
        for language in [Language.french, .english] {
            field.pass(1)
            field.shift(down: true)
            field.pass(0.1)
            field.shift(down: false)
            #expect(composer.input == .language(language))
        }
        field.pass(1)
        field.shift(down: true)
        field.pass(2.2)
        field.shift(down: false)
        #expect(composer.input == .language(.english), "a hold is no tap")
        #expect(field.told == [ShiftField.hint, ShiftField.toggle], "a tap neither hints nor toggles: \(field.told)")
    }

    @Test func theChipKeepsThePanelUpUntilTheFieldIsLeft() throws {
        let field = ShiftField()
        _ = try field.session()
        #expect(!field.panelUp, "the premise: nothing is shown")
        try field.turnMode(on: true)
        #expect(field.panelUp, "the chip is up")
        field.type("hi")
        field.escape()
        field.pass(5)
        #expect(field.panelUp, "and stays when what was typed is gone")
        field.send(.blur(sid: 1))
        #expect(!field.panelUp, "leaving the field takes it down")
        field.send(.focus(sid: 1, focus: 2, field: nil))
        field.pass(0.1)
        #expect(field.panelUp, "a field entered while the mode is on has it")
        try field.turnMode(on: false)
        #expect(!field.panelUp, "the mode off, the chip goes")
    }
}

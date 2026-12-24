import AllInOneIMETestSupport
import Foundation
import Testing
@testable import AllInOneIMECore

@Suite(.serialized)
struct FailedCommandKeepsUnreadSelectionAcceptanceTests {
    typealias Rig = SelectionReadRig

    enum Ending: CaseIterable, Sendable {
        case left, home

        var key: KeyEvent {
            switch self {
            case .left: Rig.left
            case .home: KeyEvent(keyCode: VirtualKey.home, characters: "\u{F729}")
            }
        }
    }

    enum Failure: CaseIterable, Sendable {
        case noLanguageToTranslateInto, programThatFails

        var command: String { self == .noLanguageToTranslateInto ? "translate" : "check" }
        var opens: [SettingsPlace?] { self == .noLanguageToTranslateInto ? [.translationLanguages] : [] }
    }

    static let program = CustomCommand(name: "check", type: .run, argv: ["/usr/bin/false"])

    static func rig(_ failure: Failure, told: Rig.Told, selected: Bool = true, actionKey: ActionKey) -> Rig {
        Rig(told: told, selected: selected) { services in
            var config = services.loadSettings()
            config.actionKey = actionKey
            config.outputLanguages = [.english]
            config.customCommands = [program]
            let fixed = config
            services.loadSettings = { fixed }
        }
    }

    static func fails(_ rig: Rig) -> Bool {
        rig.host.settle(timeout: 20) { if case .failed = rig.composer.phase { true } else { false } }
    }

    static func fail(_ rig: Rig, _ failure: Failure, by start: KeyEvent, sourceLocation: SourceLocation = #_sourceLocation) throws {
        rig.press(start)
        try #require(fails(rig), "the premise: the command failed: \(rig.composer.phase)", sourceLocation: sourceLocation)
        try #require(rig.composer.failureFixedIn == failure.opens.first ?? nil, "the premise: \(String(describing: rig.composer.failureFixedIn))",
                     sourceLocation: sourceLocation)
    }

    static func expectUntouched(_ rig: Rig, _ failure: Failure, _ note: String, sourceLocation: SourceLocation = #_sourceLocation) {
        #expect(rig.host.document == rig.document && rig.host.selection == rig.selection, "\(note): \(rig.shown)", sourceLocation: sourceLocation)
        #expect(rig.host.settingsOpened == failure.opens, "\(note): \(rig.host.settingsOpened)", sourceLocation: sourceLocation)
        #expect(rig.composer.phase == .idle && rig.host.panel == nil, "\(note): \(rig.composer.phase)", sourceLocation: sourceLocation)
    }

    static func type(_ failure: Failure, into rig: Rig, endingTheReadWith ending: Ending, sourceLocation: SourceLocation = #_sourceLocation) throws {
        rig.type(failure.command + " hello")
        rig.press(ending.key)
        try #require(!rig.composer.selectionPending && rig.composer.selection == nil && rig.composer.draft == "@\(failure.command) hello",
                     "the premise: the read ended, the text was not read: \(rig.shown)", sourceLocation: sourceLocation)
    }

    @Test(arguments: Ending.allCases)
    func openingTheSettingsAfterAFailureLeavesTheSelectedTextAlone(_ ending: Ending) async throws {
        try await withInterfaceLanguage("en") {
            for key in [FakeHost.enter, Rig.keypadEnter, FakeHost.space] {
                let rig = Self.rig(.noLanguageToTranslateInto, told: .notEmpty, actionKey: .enter)
                try Self.type(.noLanguageToTranslateInto, into: rig, endingTheReadWith: ending)
                try Self.fail(rig, .noLanguageToTranslateInto, by: FakeHost.enter)
                rig.press(key)
                Self.expectUntouched(rig, .noLanguageToTranslateInto, "\(key.key)")
            }
        }
    }

    @Test(arguments: Ending.allCases, Failure.allCases)
    func withAnotherActionKeyReturnAfterAFailureLeavesTheSelectedTextAlone(_ ending: Ending, _ failure: Failure) async throws {
        try await withInterfaceLanguage("en") {
            let rig = Self.rig(failure, told: .notEmpty, actionKey: .optionSpace)
            try Self.type(failure, into: rig, endingTheReadWith: ending)
            try Self.fail(rig, failure, by: optionSpace)
            rig.press(FakeHost.enter)
            Self.expectUntouched(rig, failure, "Return")
        }
    }

    @Test func theActionKeyRunsAProgramThatFailedAgainAndLeavesTheSelectedTextAlone() async throws {
        try await withInterfaceLanguage("en") {
            for key in [FakeHost.enter, Rig.keypadEnter] {
                let rig = Self.rig(.programThatFails, told: .notEmpty, actionKey: .enter)
                rig.type("check hello")
                rig.expectStillReading("typed")
                try Self.fail(rig, .programThatFails, by: FakeHost.enter)
                try #require(!rig.composer.selectionPending && rig.composer.selection == nil, "the premise: Return ended the read: \(rig.shown)")
                rig.press(key)
                let runs = if case .translating = rig.composer.phase { true } else { false }
                #expect(runs, "\(key.key), it is run again: \(rig.composer.phase)")
                #expect(Self.fails(rig), "\(key.key): \(rig.composer.phase)")
                #expect(rig.host.document == rig.document && rig.host.selection == rig.selection, "\(key.key): \(rig.shown)")
            }
        }
    }

    @Test(arguments: Failure.allCases)
    func aSelectedTextThatWasReadStaysToo(_ failure: Failure) async throws {
        try await withInterfaceLanguage("en") {
            let rig = Self.rig(failure, told: .notEmpty, actionKey: .optionSpace)
            rig.type(failure.command + " ")
            rig.host.answerFieldReads()
            try #require(rig.composer.selection?.text == Rig.selected, "the premise: the text was read: \(rig.shown)")
            try Self.fail(rig, failure, by: optionSpace)
            rig.press(FakeHost.enter)
            Self.expectUntouched(rig, failure, "Return")
        }
    }

    @Test(arguments: Failure.allCases)
    func aSelectedTextThatTheAppNeverGaveStaysToo(_ failure: Failure) async throws {
        try await withInterfaceLanguage("en") {
            for actionKey in failure == .noLanguageToTranslateInto ? [ActionKey.optionSpace, .enter] : [.optionSpace] {
                let rig = Self.rig(failure, told: .notEmpty, actionKey: actionKey)
                rig.type(failure.command + " hello")
                rig.host.selectionReadsGiveUp()
                try #require(!rig.composer.selectionPending && rig.composer.selection == nil, "the premise: the text was not read: \(rig.shown)")
                try Self.fail(rig, failure, by: actionKey == .enter ? FakeHost.enter : optionSpace)
                rig.press(FakeHost.enter)
                Self.expectUntouched(rig, failure, "Return, action key \(actionKey)")
            }
        }
    }

    @Test(arguments: Ending.allCases, Failure.allCases)
    func whereNothingIsSelectedTheTypedWordsGoIn(_ ending: Ending, _ failure: Failure) async throws {
        try await withInterfaceLanguage("en") {
            let rig = Self.rig(failure, told: .empty, selected: false, actionKey: .optionSpace)
            try Self.type(failure, into: rig, endingTheReadWith: ending)
            try Self.fail(rig, failure, by: optionSpace)
            rig.press(FakeHost.enter)
            #expect(rig.host.document == Rig.before + "hello" + Rig.after, "\(rig.shown)")
            #expect(rig.host.settingsOpened == failure.opens, "\(rig.host.settingsOpened)")
        }
    }
}

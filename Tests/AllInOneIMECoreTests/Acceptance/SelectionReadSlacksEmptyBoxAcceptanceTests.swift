import AllInOneIMETestSupport
import Foundation
import Testing
@testable import AllInOneIMECore

@Suite(.serialized)
struct SelectionReadSlacksEmptyBoxAcceptanceTests {
    typealias Failure = FailedCommandKeepsUnreadSelectionAcceptanceTests.Failure

    enum Ending: CaseIterable, Sendable {
        case gaveUp, left, home

        func end(_ box: Box) {
            switch self {
            case .gaveUp: box.host.selectionReadsGiveUp()
            case .left: box.press(SelectionReadRig.left)
            case .home: box.press(KeyEvent(keyCode: VirtualKey.home, characters: "\u{F729}"))
            }
        }
    }

    struct Box {
        let host: FakeHost
        let document: String
        let selection: Range<Int>

        init(_ document: String = "\n", trigger: String = "@", actionKey: ActionKey = .enter) {
            var config = Config.default
            config.uiLanguage = "en"
            config.commandTrigger = trigger
            config.provider = .apple
            config.claudeInBackground = false
            config.actionKey = actionKey
            config.outputLanguages = [.english]
            config.customCommands = [FailedCommandKeepsUnreadSelectionAcceptanceTests.program]
            let fixed = config
            var services = SessionServices(converter: Converter(loadConfig: { fixed }, loadJargon: { _ in [] }, appleModel: OneAtKeyAloneTests.Model()),
                                           loadSettings: { fixed })
            services.levelOne = { .engine(FakeEngine()) }
            services.programInstalled = { _ in true }
            host = FakeHost(services: services)
            host.app = BlankSelectionAcceptanceTests.slack
            host.focus()
            host.composer.setInputMode(.english)
            (self.document, selection) = (document, 0..<(document as NSString).length)
            (host.document, host.selection, host.selectionReadsWait) = (document, selection, true)
            host.press(trigger == "@" ? FakeHost.at : k(trigger), with: context(follows: true))
            #expect(host.composer.oneAt != nil && host.composer.selectionPending, "the premise: a read goes on")
        }

        func context(follows: Bool = false) -> FieldContext {
            var told = host.context
            (told.selection, told.selectionFollows) = (nil, follows)
            return told
        }

        @discardableResult
        func press(_ key: KeyEvent) -> Bool { host.press(key, with: context()) }

        func type(_ text: String, thenEndingTheReadBy ending: Ending, sourceLocation: SourceLocation = #_sourceLocation) throws {
            let start = host.composer.draft
            for character in text { press(character == " " ? FakeHost.space : k(String(character))) }
            ending.end(self)
            try #require(!host.composer.selectionPending && host.composer.selection == nil && host.composer.draft == start + text,
                         "the premise: the read is over, the text was not read: \(shown)", sourceLocation: sourceLocation)
        }

        func fail(_ failure: Failure, sourceLocation: SourceLocation = #_sourceLocation) throws {
            press(optionSpace)
            let failed = host.settle(timeout: 20) { if case .failed = host.composer.phase { true } else { false } }
            try #require(failed && host.composer.failureFixedIn == failure.opens.first ?? nil, "the premise: the command failed: \(shown)",
                         sourceLocation: sourceLocation)
        }

        var shown: String {
            "document \(host.document.debugDescription), draft \(host.composer.draft), \(host.composer.phase), rows \(host.panel?.rows.map(\.text) ?? [])"
        }

        func expectClosed(opening settings: [SettingsPlace?] = [], _ note: String, sourceLocation: SourceLocation = #_sourceLocation) {
            #expect(host.panel == nil && host.marked.isEmpty, "\(note): \(shown)", sourceLocation: sourceLocation)
            #expect(!host.composer.isComposing && host.composer.phase == .idle, "\(note): \(shown)", sourceLocation: sourceLocation)
            #expect(host.settingsOpened == settings, "\(note): \(host.settingsOpened)", sourceLocation: sourceLocation)
        }

        func expectHolds(_ words: String, opening settings: [SettingsPlace?] = [], _ note: String, sourceLocation: SourceLocation = #_sourceLocation) {
            #expect(host.document.trimmingCharacters(in: .whitespacesAndNewlines) == words, "\(note): \(shown)", sourceLocation: sourceLocation)
            expectClosed(opening: settings, note, sourceLocation: sourceLocation)
        }

        func expectUntouched(opening settings: [SettingsPlace?] = [], _ note: String, sourceLocation: SourceLocation = #_sourceLocation) {
            #expect(host.document == document && host.selection == selection, "\(note): \(shown)", sourceLocation: sourceLocation)
            expectClosed(opening: settings, note, sourceLocation: sourceLocation)
        }
    }

    @Test(arguments: ["@", "~"], Ending.allCases)
    func theWordsTypedGoInAsTyped(trigger: String, ending: Ending) async throws {
        try await withInterfaceLanguage("en") {
            for key in [FakeHost.escape, shiftEnterKey] {
                let box = Box(trigger: trigger)
                try box.type("tr hello", thenEndingTheReadBy: ending)
                #expect(box.press(key), "\(key.key)")
                box.expectHolds(trigger + "tr hello", "\(key.key)")
            }
        }
    }

    @Test(arguments: Failure.allCases, Ending.allCases)
    func returnAfterAFailedCommandPutsTheWordsIn(_ failure: Failure, ending: Ending) async throws {
        try await withInterfaceLanguage("en") {
            let box = Box(actionKey: .optionSpace)
            try box.type(failure.command + " hello", thenEndingTheReadBy: ending)
            try box.fail(failure)
            #expect(box.press(FakeHost.enter))
            box.expectHolds("hello", opening: failure.opens, "Return")
        }
    }

    @Test(arguments: ["@", "~"])
    func theRightArrowAfterTheSentencePutsItInAndGoesToTheApp(trigger: String) async throws {
        try await withInterfaceLanguage("en") {
            let box = Box(trigger: trigger)
            try box.type("tr hello", thenEndingTheReadBy: .gaveUp)
            #expect(!box.press(FakeHost.right), "the key didn't reach the app")
            box.expectHolds(trigger + "tr hello", "the right arrow")
        }
    }

    @Test(arguments: Ending.allCases)
    func aSelectedTextOfTwoCharactersIsLeftAlone(ending: Ending) async throws {
        try await withInterfaceLanguage("en") {
            for key in [FakeHost.escape, shiftEnterKey] {
                let box = Box("ok")
                try box.type("tr hello", thenEndingTheReadBy: ending)
                #expect(box.press(key), "\(key.key)")
                box.expectUntouched("\(key.key)")
            }
            for failure in Failure.allCases {
                let box = Box("ok", actionKey: .optionSpace)
                try box.type(failure.command + " hello", thenEndingTheReadBy: ending)
                try box.fail(failure)
                #expect(box.press(FakeHost.enter))
                box.expectUntouched(opening: failure.opens, "\(failure), Return")
            }
        }
    }
}

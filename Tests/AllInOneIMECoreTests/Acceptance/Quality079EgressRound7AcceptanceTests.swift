import Foundation
import Testing
@testable import AllInOneIMECore
import AllInOneIMETestSupport

@Suite(.serialized)
struct Quality079EgressRound7AcceptanceTests {
    typealias Review = Quality079EgressReviewAcceptanceTests
    typealias Review3 = Quality079EgressReview3AcceptanceTests

    enum Entry: String, CaseIterable, CustomTestStringConvertible, Sendable {
        case agentInTerminal
        case agentInBackground
        case customCommand
        var testDescription: String { rawValue }

        func prepare(_ rig: ESRig) -> String {
            switch self {
            case .agentInTerminal:
                return "agent"
            case .agentInBackground:
                rig.edit { $0.claudeInBackground = true }
                return "agent"
            case .customCommand:
                rig.edit { $0.customCommands.append(CustomCommand(name: "deploy", type: .terminal, argv: ["deploy", "--note", "{input}"])) }
                return "deploy"
            }
        }

        var sink: String { self == .agentInBackground ? "background agent" : "terminal" }
    }

    struct Pressed {
        let before: String
        let after: String
        let went: [String]
        let notice: String?
    }

    static func press(_ rig: ESRig, _ file: Review3.SettingsFile, sink: String? = nil, control: String) -> Pressed {
        let before = rig.composer.draft
        let mark = rig.mark()
        file.unreadable.withLock { $0 = sink == nil }
        rig.host.press(FakeHost.enter)
        if let sink {
            rig.waitUntilSent(to: sink, after: mark)
        } else {
            rig.host.settle(timeout: 10) { rig.host.session.notice?.contains(Egress.unreadable(language: "en")) == true }
            rig.wait(0.5)
        }
        return Pressed(before: before, after: rig.composer.draft, went: Review3.went(rig.sinks(after: mark), control),
                       notice: rig.host.session.notice)
    }

    @Test(arguments: Entry.allCases)
    func anUnreadableSettingsFileKeepsTheDraft(_ entry: Entry) async throws {
        try await withInterfaceLanguage("en") {
            let control = Review.control()
            let rig = ESRig(words: ["Zorquil" + ESSentinel.letters(6)], app: ESRig.editor)
            let file = Review3.SettingsFile(rig)
            rig.pick(entry.prepare(rig))
            rig.host.type("\(control) fix it")
            try #require(rig.composer.draft.contains(control), "the premise: the text is in the draft: \(rig.composer.draft)")
            let pressed = Self.press(rig, file, control: control)
            #expect(pressed.went.isEmpty, "\(entry): launched with the settings file unreadable: \(pressed.went)")
            let refusal = Egress.unreadable(language: "en")
            #expect(pressed.notice?.contains(refusal) == true, "\(entry): the notice isn't the refusal: \(pressed.notice ?? "none")")
            #expect(pressed.after == pressed.before,
                    "\(entry): refused, but the draft is lost: \(pressed.before.debugDescription) → \(pressed.after.debugDescription)")
            let again = Self.press(rig, file, sink: entry.sink, control: control)
            #expect(again.went.contains { $0.hasPrefix(entry.sink) },
                    "\(entry): the file read again, ⏎ didn't launch what was written: \(again.went)")
        }
    }

    @Test(arguments: Entry.allCases)
    func aReadableSettingsFileLaunchesAndClearsTheDraft(_ entry: Entry) async throws {
        try await withInterfaceLanguage("en") {
            let control = Review.control()
            let rig = ESRig(words: ["Zorquil" + ESSentinel.letters(6)], app: ESRig.editor)
            let file = Review3.SettingsFile(rig)
            rig.pick(entry.prepare(rig))
            rig.host.type("\(control) fix it")
            try #require(rig.composer.draft.contains(control), "the premise: the text is in the draft: \(rig.composer.draft)")
            let pressed = Self.press(rig, file, sink: entry.sink, control: control)
            #expect(pressed.went.contains { $0.hasPrefix(entry.sink) }, "\(entry): didn't launch: \(pressed.went)")
            #expect(!pressed.after.contains(control), "\(entry): launched, but the draft stays: \(pressed.after.debugDescription)")
            #expect(pressed.notice?.contains(Egress.unreadable(language: "en")) != true,
                    "\(entry): the refusal is up with the file readable: \(pressed.notice ?? "none")")
        }
    }
}

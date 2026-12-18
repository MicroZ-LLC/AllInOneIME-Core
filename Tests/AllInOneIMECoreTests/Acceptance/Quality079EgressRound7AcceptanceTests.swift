import Foundation
import Testing
@testable import AllInOneIMECore
import AllInOneIMETestSupport

// Round 7 of 0.7.9/egress-sentinel (at ea681d7): a regression against release-0.7.9, reproduced end to end through a
// real `InputSession` (the sentinel's rig and the third review's settings file, used as they are). Written by a separate
// test author (AGENTS.md rule 11).
//
// Every launch that goes through `Composer.startInTerminal` (`@agent` in Terminal, `@agent` in the background, a custom
// terminal command) clears the draft as the key comes (`finish(committing: "")`), and the session checks what goes off
// the key's thread afterwards (`InputSession.leaving`). With the settings file unreadable at the key, that check refuses
// (`Egress.Verdict.unreadable`) and says so (`Egress.unreadable`), but the draft is gone already: what the user typed or
// pasted is lost, and nothing was sent. Wanted: refused with that notice, the draft exactly as it was, so that the user
// can fix the file and press ⏎ again. With the file readable nothing changes: it launches and the draft is cleared.

@Suite(.serialized)
struct Quality079EgressRound7AcceptanceTests {
    typealias Review = Quality079EgressReviewAcceptanceTests
    typealias Review3 = Quality079EgressReview3AcceptanceTests

    /// The entries that go through `Composer.startInTerminal`.
    enum Entry: String, CaseIterable, CustomTestStringConvertible, Sendable {
        /// `@agent`, started in Terminal (the terminal hand-off).
        case agentInTerminal
        /// `@agent` with `claudeInBackground`: started in the background.
        case agentInBackground
        /// `@deploy`, a custom terminal command whose program gets the text in an argument.
        case customCommand
        var testDescription: String { rawValue }

        /// The command picked, after the rig is set for it.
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

        /// The sink the launch reaches.
        var sink: String { self == .agentInBackground ? "background agent" : "terminal" }
    }

    /// The draft `@<command> <control> fix it` written, ⏎ pressed with the settings file `unreadable` or not, the
    /// session's work handed over: the draft before and after, what went, the notice.
    struct Pressed {
        let before: String
        let after: String
        let went: [String]
        let notice: String?
    }

    static func press(_ rig: ESRig, _ file: Review3.SettingsFile, unreadable: Bool, control: String) -> Pressed {
        let before = rig.composer.draft
        let mark = rig.mark()
        file.unreadable.withLock { $0 = unreadable }
        rig.host.press(FakeHost.enter)
        rig.wait(0.5)
        return Pressed(before: before, after: rig.composer.draft, went: Review3.went(rig.sinks(after: mark), control),
                       notice: rig.host.session.notice)
    }

    /// The settings file stops parsing before ⏎: nothing goes, the notice says why (`Egress.unreadable`), and the draft
    /// stays exactly as it was. Read again, ⏎ once more launches it.
    @Test(arguments: Entry.allCases)
    func anUnreadableSettingsFileKeepsTheDraft(_ entry: Entry) async throws {
        try await withInterfaceLanguage("en") {
            let control = Review.control()
            let rig = ESRig(words: ["Zorquil" + ESSentinel.letters(6)], app: ESRig.editor)
            let file = Review3.SettingsFile(rig)
            rig.pick(entry.prepare(rig))
            rig.host.type("\(control) fix it")
            try #require(rig.composer.draft.contains(control), "the premise: the text is in the draft: \(rig.composer.draft)")
            let pressed = Self.press(rig, file, unreadable: true, control: control)
            #expect(pressed.went.isEmpty, "\(entry): launched with the settings file unreadable: \(pressed.went)")
            let refusal = Egress.unreadable(language: "en")
            #expect(pressed.notice?.contains(refusal) == true, "\(entry): the notice isn't the refusal: \(pressed.notice ?? "none")")
            #expect(pressed.after == pressed.before,
                    "\(entry): refused, but the draft is lost: \(pressed.before.debugDescription) → \(pressed.after.debugDescription)")
            // The file fixed, ⏎ again: it goes.
            let again = Self.press(rig, file, unreadable: false, control: control)
            #expect(again.went.contains { $0.hasPrefix(entry.sink) },
                    "\(entry): the file read again, ⏎ didn't launch what was written: \(again.went)")
        }
    }

    /// The control: the settings file readable, ⏎ launches it and the draft is cleared, as on release-0.7.9.
    @Test(arguments: Entry.allCases)
    func aReadableSettingsFileLaunchesAndClearsTheDraft(_ entry: Entry) async throws {
        try await withInterfaceLanguage("en") {
            let control = Review.control()
            let rig = ESRig(words: ["Zorquil" + ESSentinel.letters(6)], app: ESRig.editor)
            let file = Review3.SettingsFile(rig)
            rig.pick(entry.prepare(rig))
            rig.host.type("\(control) fix it")
            try #require(rig.composer.draft.contains(control), "the premise: the text is in the draft: \(rig.composer.draft)")
            let pressed = Self.press(rig, file, unreadable: false, control: control)
            #expect(pressed.went.contains { $0.hasPrefix(entry.sink) }, "\(entry): didn't launch: \(pressed.went)")
            #expect(!pressed.after.contains(control), "\(entry): launched, but the draft stays: \(pressed.after.debugDescription)")
            #expect(pressed.notice?.contains(Egress.unreadable(language: "en")) != true,
                    "\(entry): the refusal is up with the file readable: \(pressed.notice ?? "none")")
        }
    }
}

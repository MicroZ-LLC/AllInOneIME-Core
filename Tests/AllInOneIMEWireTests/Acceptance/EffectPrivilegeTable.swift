@testable import AllInOneIMECore
@testable import AllInOneIMEWire
import Foundation
import Testing

// The effect table (quality plan 0.7.9, row 20; 1-F4): for every case of `Composer.Effect`, and for each payload whose
// privilege differs (`startRefine`'s refinement, `report`'s step), what `ComposerSession` decides today: whether it is
// privileged (an untrusted client never gets it; from a key the client must own the foreground, §8), whether it lets
// the engine's window or another program come to the front (`allowForeground`, §6), which way the adapter routes it, the
// request id it carries, and what a refusal hands back to the Composer so the request doesn't stay pending.
//
// Exhaustive by construction:
// - `EffectCase.init(_:)` names every case in a `switch` with no `default:`. A case added to `Composer.Effect` doesn't
//   compile here until it gets a name, which adds it to `EffectCase.allCases`.
// - `everyCaseHasARow` fails until that name has a row in `EffectTable.rows`, and `theTableHasFiftyThreeCases` pins
//   the count as a literal, so the new case shows up as a diff of this file.
// - `rowsAreNamedForTheirEffect` checks each name against the effect's own case name (its `String(describing:)`): a
//   new case mapped onto an old name in the `switch` fails there as soon as it has a row, and without a row the
//   mapping is a line a reviewer reads in the diff.
// The expected values are literals in the rows, never computed from `ComposerSession`; the checks call the production
// code and compare.
//
// Values that look wrong for the intent written in the code are pinned as they are and marked "SUSPICIOUS".
//
// The checks, by behaviour: the table's own and the classification (`EffectPrivilegeTableAcceptanceTests`), what each
// client gets from each origin (`EffectPrivilegeByClientAcceptanceTests`), the 13 refusal paths
// (`EffectPrivilegeRefusalPathsAcceptanceTests`), the foreground asked again for each key
// (`EffectPrivilegeForegroundPerKeyAcceptanceTests`); the session they run in is `EffectPrivilegeTableSupport.swift`'s.

// MARK: - The cases

/// One name per case of `Composer.Effect`.
enum EffectCase: String, CaseIterable, Sendable {
    case updateMarkedText, commit, commitAfterKey, replaceSelection, typeOut, startConversion, startCommand, startRefine,
         search, open, openLink, runInTerminal, continueInClaudeCode, continueInAgent, continueInCodex,
         continueClaudeSession, launchInTerminal, startBackgroundAgent, listAgents, openSettings, openSettingsAt, saveNote,
         previewReminder, addReminder, startRun, startScript, startBackgroundScript, detachScript, refreshList, sendMessage,
         commandUsed, candidateRemoved, rememberQuestion, reask, startPlan, copy, copyWeekStatsImage, readClipboard,
         recognizeText, readFrontContext, frontPause, cancelConversion, showPanel, hidePanel, notice, report,
         inputLanguageChanged, armVoice, startVoice, stopVoice, cancelVoice, startTranslateMode, moveCaret

    /// No `default:` on purpose: see the top of the file.
    init(_ effect: Composer.Effect) {
        switch effect {
        case .updateMarkedText: self = .updateMarkedText
        case .commit: self = .commit
        case .commitAfterKey: self = .commitAfterKey
        case .replaceSelection: self = .replaceSelection
        case .typeOut: self = .typeOut
        case .startConversion: self = .startConversion
        case .startCommand: self = .startCommand
        case .startRefine: self = .startRefine
        case .search: self = .search
        case .open: self = .open
        case .openLink: self = .openLink
        case .runInTerminal: self = .runInTerminal
        case .continueInClaudeCode: self = .continueInClaudeCode
        case .continueInAgent: self = .continueInAgent
        case .continueInCodex: self = .continueInCodex
        case .continueClaudeSession: self = .continueClaudeSession
        case .launchInTerminal: self = .launchInTerminal
        case .startBackgroundAgent: self = .startBackgroundAgent
        case .listAgents: self = .listAgents
        case .openSettings: self = .openSettings
        case .openSettingsAt: self = .openSettingsAt
        case .saveNote: self = .saveNote
        case .previewReminder: self = .previewReminder
        case .addReminder: self = .addReminder
        case .startRun: self = .startRun
        case .startScript: self = .startScript
        case .startBackgroundScript: self = .startBackgroundScript
        case .detachScript: self = .detachScript
        case .refreshList: self = .refreshList
        case .sendMessage: self = .sendMessage
        case .commandUsed: self = .commandUsed
        case .candidateRemoved: self = .candidateRemoved
        case .rememberQuestion: self = .rememberQuestion
        case .reask: self = .reask
        case .startPlan: self = .startPlan
        case .copy: self = .copy
        case .copyWeekStatsImage: self = .copyWeekStatsImage
        case .readClipboard: self = .readClipboard
        case .recognizeText: self = .recognizeText
        case .readFrontContext: self = .readFrontContext
        case .frontPause: self = .frontPause
        case .cancelConversion: self = .cancelConversion
        case .showPanel: self = .showPanel
        case .hidePanel: self = .hidePanel
        case .notice: self = .notice
        case .report: self = .report
        case .inputLanguageChanged: self = .inputLanguageChanged
        case .armVoice: self = .armVoice
        case .startVoice: self = .startVoice
        case .stopVoice: self = .stopVoice
        case .cancelVoice: self = .cancelVoice
        case .startTranslateMode: self = .startTranslateMode
        case .moveCaret: self = .moveCaret
        }
    }
}

// MARK: - The table

/// When the client's foreground is checked before the effect runs (`ComposerSession.refusal(of:from:)`).
enum ForegroundCheck: Sendable {
    /// Never: not privileged.
    case none
    /// For an effect from a key only (a click in the engine's panel, or later work, runs it).
    case fromAKey
    /// From a key, and again right before it runs from later work (`readFrontContext` after a typing pause).
    case always
}

/// Where `ComposerSession.map` sends the effect.
enum Route: Sendable {
    /// Turned into an output (`commit`, `panel`) by the adapter itself: never refused, never the host's.
    case output
    /// Past the trust check, to the `WireHost`.
    case host
}

/// What a refusal hands back to the Composer (`ComposerSession.refuse`), for the request `id` the effect carries.
enum Refusal: Equatable, Sendable {
    /// Not privileged: never refused.
    case never
    /// Refused with the notice only: nothing is handed back.
    case noticeOnly
    case fail(id: Int)
    case pasted(id: Int)
    case frontContextFailed(id: Int)
    case recognitionFailed(id: Int)
    case voiceFailed(id: Int)

    var handsBack: Int? {
        switch self {
        case .never, .noticeOnly: nil
        case let .fail(id), let .pasted(id), let .frontContextFailed(id), let .recognitionFailed(id), let .voiceFailed(id): id
        }
    }
}

struct EffectRow: Sendable, CustomTestStringConvertible {
    let label: String
    let effect: Composer.Effect
    let privileged: Bool
    let foreground: Bool
    let check: ForegroundCheck
    let route: Route
    /// The request id the effect carries (nil: none).
    let id: Int?
    let refused: Refusal

    init(_ effect: Composer.Effect, _ privileged: Bool, _ foreground: Bool, _ check: ForegroundCheck, _ route: Route,
         _ id: Int?, _ refused: Refusal, _ variant: String? = nil) {
        let name = EffectCase(effect).rawValue
        self.label = variant.map { "\(name) · \($0)" } ?? name
        (self.effect, self.privileged, self.foreground, self.check, self.route, self.id, self.refused)
            = (effect, privileged, foreground, check, route, id, refused)
    }

    var testDescription: String { label }
}

/// Payloads for the rows.
enum Sample {
    static let selection = Composer.Selection(text: "Alex Chen", range: 0..<9)
    static let respond = Command.catalog([CustomCommand(name: "respond", type: .prompt, prompt: "Write a reply.")])
        .first { $0.name == "respond" }!
    static let script = Command.catalog([], scripts: [ScriptCommand(file: URL(fileURLWithPath: "/tmp/effect-table/uuid.sh"),
                                                                    name: "uuid")]).first { $0.name == "uuid" }!
    static let plan = CommandPlan.make("hi @js 1", commands: Command.builtins)
    static let reminder = ReminderDraft(title: "Call Alex", due: DateComponents(year: 2026, month: 12, day: 18, hour: 15),
                                        hasTime: true)
    static let recipient = Recipient(name: "Alex Chen", handle: "alex@example.com")
    static let entry = QuestionHistory.Entry(question: "what is rust", answer: "A language.", date: Date(timeIntervalSince1970: 1))
    static let translate = TranslateMode.Session(target: .english)

    static func refine(_ request: Refinement.Request) -> Refinement {
        Refinement(request: request, turns: [Refinement.Turn(answer: ConversionResult(versions: [CandidateLine("Hi")]),
                                                             instruction: "shorter")])
    }
}

enum EffectTable {
    typealias R = EffectRow

    static let rows: [EffectRow] = [
        // ── Typing: the adapter's own outputs ─────────────────────────────────── priv   front  check      route  id   refused
        R(.updateMarkedText,                                                        false, false, .none,     .output, nil, .never),
        R(.commit("Alex"),                                                          false, false, .none,     .output, nil, .never),
        R(.commitAfterKey("Alex"),                                                  false, false, .none,     .output, nil, .never),
        R(.replaceSelection("Alex", Sample.selection),                              false, false, .none,     .output, nil, .never),
        R(.typeOut("Alex"),                                                         false, false, .none,     .output, nil, .never),
        R(.showPanel,                                                               false, false, .none,     .output, nil, .never),
        R(.hidePanel,                                                               false, false, .none,     .output, nil, .never),

        // ── Typing: the host's, never refused ──────────────────────────────────
        R(.moveCaret(back: 2),                                                      false, false, .none,     .host,   nil, .never),
        R(.inputLanguageChanged(.english),                                          false, false, .none,     .host,   nil, .never),
        R(.notice("Saved"),                                                         false, false, .none,     .host,   nil, .never),

        // ── AI on the client's own text ──────────────────────────────────────
        R(.startConversion(input: "hi", id: 6),                                     false, false, .none,     .host,   6,   .never),
        R(.startTranslateMode(input: "hi", session: Sample.translate, id: 52),      false, false, .none,     .host,   52,  .never),
        R(.cancelConversion,                                                        false, false, .none,     .host,   nil, .never),
        // startRefine: privileged when the refinement is a conversation's next round (`isConversationRound`).
        R(.startRefine(Sample.refine(.writing(.improve, input: "hi")), id: 8),     true,  false, .fromAKey, .host,   8,   .fail(id: 8),  "writing @improve"),
        R(.startRefine(Sample.refine(.writing(.translate, input: "hi")), id: 8),   true,  false, .fromAKey, .host,   8,   .fail(id: 8),  "writing @translate"),
        R(.startRefine(Sample.refine(.writing(nil, input: "hi")), id: 8),          true,  false, .fromAKey, .host,   8,   .fail(id: 8),  "writing, no command"),
        R(.startRefine(Sample.refine(.command(.question, input: "hi")), id: 8),    true,  false, .fromAKey, .host,   8,   .fail(id: 8),  "@question"),
        R(.startRefine(Sample.refine(.command(Sample.respond, input: "hi")), id: 8), true, false, .fromAKey, .host,   8,   .fail(id: 8),  "a prompt command"),
        R(.startRefine(Sample.refine(.command(.reply, input: "hi")), id: 8),       false, false, .none,     .host,   8,   .never,        "@reply"),
        R(.startRefine(Sample.refine(.command(.edit, input: "hi")), id: 8),        false, false, .none,     .host,   8,   .never,        "edit on a selection"),

        // ── Requests that go out, run or search ───────────────────────────────
        R(.startCommand(.question, input: "hi", id: 7),                             true,  false, .fromAKey, .host,   7,   .fail(id: 7)),
        R(.search(query: "notes", id: 9),                                           true,  false, .fromAKey, .host,   9,   .fail(id: 9)),
        R(.listAgents(id: 19),                                                      true,  false, .fromAKey, .host,   19,  .fail(id: 19)),
        R(.previewReminder(input: "call Alex", id: 23),                             true,  false, .fromAKey, .host,   23,  .fail(id: 23)),
        R(.startRun(.js, input: "1+1", id: 25),                                     true,  false, .fromAKey, .host,   25,  .fail(id: 25)),
        R(.startScript(Sample.script, arguments: ["a"], query: "a", id: 26, action: false), true, false, .fromAKey, .host, 26, .fail(id: 26)),
        R(.reask(.question, input: "what is rust", id: 34),                         true,  false, .fromAKey, .host,   34,  .fail(id: 34)),
        R(.startPlan(outer: .improve, plan: Sample.plan, id: 35),                   true,  false, .fromAKey, .host,   35,  .fail(id: 35)),
        R(.startBackgroundScript(Sample.script, arguments: ["a"], query: "a"),      true,  false, .fromAKey, .host,   nil, .noticeOnly),
        R(.startBackgroundAgent(prompt: "fix the build"),                           true,  false, .fromAKey, .host,   nil, .noticeOnly),
        // A `show` script that keeps running: the run itself was `startScript`'s.
        R(.detachScript(id: 28),                                                    false, false, .none,     .host,   28,  .never),
        // SUSPICIOUS: "the `list` command being typed now" runs a script now (the Mac's `scheduleListRun(now:)`), and the
        // intent of `isPrivileged` is that effects that run are privileged; an untrusted client gets it. (The host also
        // runs the list as the text changes, with no effect at all, which is outside this table.)
        R(.refreshList,                                                             false, false, .none,     .host,   nil, .never),

        // ── Programs and windows that come to the front ───────────────────────
        R(.open(path: "/tmp/effect-table/notes.txt"),                               true,  true,  .fromAKey, .host,   nil, .noticeOnly),
        R(.openLink(URL(string: "https://example.com/?q=hi")!),                     true,  true,  .fromAKey, .host,   nil, .noticeOnly),
        R(.runInTerminal(prompt: "fix the build"),                                  true,  true,  .fromAKey, .host,   nil, .noticeOnly),
        R(.continueInClaudeCode(prompt: "go on"),                                   true,  true,  .fromAKey, .host,   nil, .noticeOnly),
        R(.continueInAgent(.gemini, prompt: "go on"),                               true,  true,  .fromAKey, .host,   nil, .noticeOnly),
        R(.continueInCodex(prompt: "go on"),                                        true,  true,  .fromAKey, .host,   nil, .noticeOnly),
        R(.continueClaudeSession(followUp: "and then?"),                            true,  true,  .fromAKey, .host,   nil, .noticeOnly),
        R(.launchInTerminal(argv: ["zsh", "-c", "ls"]),                             true,  true,  .fromAKey, .host,   nil, .noticeOnly),
        R(.openSettings,                                                            true,  true,  .fromAKey, .host,   nil, .noticeOnly),
        R(.openSettingsAt(.weekStats),                                              true,  true,  .fromAKey, .host,   nil, .noticeOnly),

        // ── Sends, keeps, the clipboard ─────────────────────────────────────
        R(.saveNote(text: "buy milk"),                                              true,  false, .fromAKey, .host,   nil, .noticeOnly),
        R(.addReminder(Sample.reminder, input: "call Alex at 3"),                   true,  false, .fromAKey, .host,   nil, .noticeOnly),
        R(.sendMessage(Sample.recipient, text: "hi", command: .imessage),           true,  false, .fromAKey, .host,   nil, .noticeOnly),
        R(.rememberQuestion(Sample.entry),                                          true,  false, .fromAKey, .host,   nil, .noticeOnly),
        // SUSPICIOUS: both are written to the user's files by the host (`saveCommandUsage`, `removeCandidate`), and the
        // intent says effects that "keep" are privileged (`rememberQuestion` is); an untrusted client gets them.
        R(.commandUsed("question"),                                                 false, false, .none,     .host,   nil, .never),
        R(.candidateRemoved("Alex"),                                                false, false, .none,     .host,   nil, .never),
        R(.copy("Alex"),                                                            true,  false, .fromAKey, .host,   nil, .noticeOnly),
        R(.copyWeekStatsImage,                                                      true,  false, .fromAKey, .host,   nil, .noticeOnly),

        // ── Reads ────────────────────────────────────────────────────────
        R(.readClipboard(id: 38),                                                   true,  false, .fromAKey, .host,   38,  .pasted(id: 38)),
        R(.recognizeText(image: Data([0x89, 0x50]), id: 39),                        true,  false, .fromAKey, .host,   39,  .recognitionFailed(id: 39)),
        R(.readFrontContext(id: 40),                                                true,  false, .always,   .host,   40,  .frontContextFailed(id: 40)),
        R(.frontPause(id: 41),                                                      false, false, .none,     .host,   41,  .never),
        // NOTE: `.deadline` carries the report's request id, but a refusal hands nothing back: the request itself is the
        // `startCommand` that comes with it, refused with it (`Composer.startReport`).
        R(.report(.deadline(id: 46, seconds: 8)),                                   true,  false, .fromAKey, .host,   46,  .noticeOnly,  "deadline"),
        R(.report(.copyScreenshot(panel: true)),                                    true,  false, .fromAKey, .host,   nil, .noticeOnly,  "copyScreenshot"),

        // ── Voice ────────────────────────────────────────────────────────
        R(.armVoice(delay: 0.4),                                                    true,  false, .fromAKey, .host,   nil, .noticeOnly),
        R(.startVoice(id: 49, language: .english),                                  true,  false, .fromAKey, .host,   49,  .voiceFailed(id: 49)),
        R(.stopVoice(id: 50),                                                       false, false, .none,     .host,   50,  .never),
        R(.cancelVoice(id: 51),                                                     false, false, .none,     .host,   51,  .never),
    ]

    /// What the client is handed for each `.output` row, exactly, in a fresh session (nothing typed, the panel hidden),
    /// for every client and from every origin. (A `.host` row is handed to the host as it is: its own payload.)
    static let outputs: [EffectCase: [Output]] = [
        .updateMarkedText: [],  // nothing typed: the panel stays hidden, and the client is told nothing
        .commit: [.commit(text: "Alex")],
        .commitAfterKey: [.commit(text: "Alex", afterKey: true)],
        .replaceSelection: [.commit(text: "Alex")],  // replaces the selection: no composition to extend
        .typeOut: [.commit(text: "Alex")],  // in one go
        .showPanel: [.panel(shown: true)],
        .hidePanel: [],  // hidden already
    ]
}

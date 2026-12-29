@testable import AllInOneIMECore
@testable import AllInOneIMEWire
import Foundation
import Testing

enum EffectCase: String, CaseIterable, Sendable {
    case updateMarkedText, commit, commitAfterKey, replaceSelection, typeOut, startConversion, startCommand, startRefine,
         search, open, openLink, runInTerminal, continueInClaudeCode, continueInAgent, continueInCodex,
         continueClaudeSession, launchInTerminal, startBackgroundAgent, listAgents, openSettings, openSettingsAt, saveNote,
         previewReminder, addReminder, startRun, startScript, startBackgroundScript, detachScript, refreshList, sendMessage,
         commandUsed, candidateRemoved, rememberQuestion, reask, startPlan, copy, copyWeekStatsImage, lockKeyboard,
         readClipboard, recognizeText, readFrontContext, frontPause, cancelConversion, showPanel, hidePanel, notice, report,
         inputLanguageChanged, armVoice, startVoice, stopVoice, cancelVoice, startTranslateMode, moveCaret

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
        case .lockKeyboard: self = .lockKeyboard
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

enum ForegroundCheck: Sendable {
    case none
    case fromAKey
    case always
}

enum Route: Sendable {
    case output
    case host
}

enum Refusal: Equatable, Sendable {
    case never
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
        R(.updateMarkedText,                                                        false, false, .none,     .output, nil, .never),
        R(.commit("Alex"),                                                          false, false, .none,     .output, nil, .never),
        R(.commitAfterKey("Alex"),                                                  false, false, .none,     .output, nil, .never),
        R(.replaceSelection("Alex", Sample.selection),                              false, false, .none,     .output, nil, .never),
        R(.typeOut("Alex"),                                                         false, false, .none,     .output, nil, .never),
        R(.showPanel,                                                               false, false, .none,     .output, nil, .never),
        R(.hidePanel,                                                               false, false, .none,     .output, nil, .never),

        R(.moveCaret(back: 2),                                                      false, false, .none,     .host,   nil, .never),
        R(.inputLanguageChanged(.english),                                          false, false, .none,     .host,   nil, .never),
        R(.notice("Saved"),                                                         false, false, .none,     .host,   nil, .never),

        R(.startConversion(input: "hi", id: 6),                                     false, false, .none,     .host,   6,   .never),
        R(.startTranslateMode(input: "hi", session: Sample.translate, id: 52),      false, false, .none,     .host,   52,  .never),
        R(.cancelConversion,                                                        false, false, .none,     .host,   nil, .never),
        R(.startRefine(Sample.refine(.writing(.improve, input: "hi")), id: 8),     true,  false, .fromAKey, .host,   8,   .fail(id: 8),  "writing @improve"),
        R(.startRefine(Sample.refine(.writing(.translate, input: "hi")), id: 8),   true,  false, .fromAKey, .host,   8,   .fail(id: 8),  "writing @translate"),
        R(.startRefine(Sample.refine(.writing(nil, input: "hi")), id: 8),          true,  false, .fromAKey, .host,   8,   .fail(id: 8),  "writing, no command"),
        R(.startRefine(Sample.refine(.command(.question, input: "hi")), id: 8),    true,  false, .fromAKey, .host,   8,   .fail(id: 8),  "@question"),
        R(.startRefine(Sample.refine(.command(Sample.respond, input: "hi")), id: 8), true, false, .fromAKey, .host,   8,   .fail(id: 8),  "a prompt command"),
        R(.startRefine(Sample.refine(.command(.reply, input: "hi")), id: 8),       false, false, .none,     .host,   8,   .never,        "@reply"),
        R(.startRefine(Sample.refine(.command(.edit, input: "hi")), id: 8),        false, false, .none,     .host,   8,   .never,        "edit on a selection"),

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
        R(.detachScript(id: 28),                                                    false, false, .none,     .host,   28,  .never),
        R(.refreshList,                                                             false, false, .none,     .host,   nil, .never),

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

        R(.saveNote(text: "buy milk"),                                              true,  false, .fromAKey, .host,   nil, .noticeOnly),
        R(.addReminder(Sample.reminder, input: "call Alex at 3"),                   true,  false, .fromAKey, .host,   nil, .noticeOnly),
        R(.sendMessage(Sample.recipient, text: "hi", command: .imessage),           true,  false, .fromAKey, .host,   nil, .noticeOnly),
        R(.rememberQuestion(Sample.entry),                                          true,  false, .fromAKey, .host,   nil, .noticeOnly),
        R(.commandUsed("question"),                                                 false, false, .none,     .host,   nil, .never),
        R(.candidateRemoved("Alex"),                                                false, false, .none,     .host,   nil, .never),
        R(.copy("Alex"),                                                            true,  false, .fromAKey, .host,   nil, .noticeOnly),
        R(.copyWeekStatsImage,                                                      true,  false, .fromAKey, .host,   nil, .noticeOnly),
        R(.lockKeyboard,                                                            true,  false, .fromAKey, .host,   nil, .noticeOnly),

        R(.readClipboard(id: 38),                                                   true,  false, .fromAKey, .host,   38,  .pasted(id: 38)),
        R(.recognizeText(image: Data([0x89, 0x50]), id: 39),                        true,  false, .fromAKey, .host,   39,  .recognitionFailed(id: 39)),
        R(.readFrontContext(id: 40),                                                true,  false, .always,   .host,   40,  .frontContextFailed(id: 40)),
        R(.frontPause(id: 41),                                                      false, false, .none,     .host,   41,  .never),
        R(.report(.deadline(id: 46, seconds: 8)),                                   true,  false, .fromAKey, .host,   46,  .noticeOnly,  "deadline"),
        R(.report(.copyScreenshot(panel: true)),                                    true,  false, .fromAKey, .host,   nil, .noticeOnly,  "copyScreenshot"),

        R(.armVoice(delay: 0.4),                                                    true,  false, .fromAKey, .host,   nil, .noticeOnly),
        R(.startVoice(id: 49, language: .english),                                  true,  false, .fromAKey, .host,   49,  .voiceFailed(id: 49)),
        R(.stopVoice(id: 50),                                                       false, false, .none,     .host,   50,  .never),
        R(.cancelVoice(id: 51),                                                     false, false, .none,     .host,   51,  .never),
    ]

    static let outputs: [EffectCase: [Output]] = [
        .updateMarkedText: [],
        .commit: [.commit(text: "Alex")],
        .commitAfterKey: [.commit(text: "Alex", afterKey: true)],
        .replaceSelection: [.commit(text: "Alex")],
        .typeOut: [.commit(text: "Alex")],
        .showPanel: [.panel(shown: true)],
        .hidePanel: [],
    ]
}

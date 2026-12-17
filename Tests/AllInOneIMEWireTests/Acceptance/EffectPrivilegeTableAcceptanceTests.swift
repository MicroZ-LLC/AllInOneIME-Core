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
}

// MARK: - A session to check them in

/// A session whose composer is driven by hand; `TestHost` records what the host was asked to do.
struct Rig {
    let composer: Composer
    let host = TestHost()
    let session: ComposerSession

    init(_ peer: WirePeer, foreground: Bool = true, allowsForeground: Bool = true) {
        composer = Composer(engine: LatinEngine(), voiceEnabled: true, actionKey: .enter)
        composer.setInputMode(.english)
        host.foreground = foreground
        session = ComposerSession(sid: 1, field: GoldenWriter.notepad, peer: peer, composer: composer, host: host,
                                  allowsForeground: allowsForeground, enqueue: { $0() })
    }

    func map(_ effects: [Composer.Effect], from origin: ComposerSession.Origin) -> [Output] {
        session.map(effects, from: origin)
    }

    var performed: [String] { host.performed }
}

extension WirePeer {
    static let untrustedClient = WirePeer(pid: 9999, integrity: .untrusted)
    static let sandboxedClient = WirePeer(pid: 9998, integrity: .medium, appContainer: true)
}

/// The request id in an effect's payload, by reflection: a check on the table's own `id` column.
func carriedID(_ value: Any) -> Int? {
    for child in Mirror(reflecting: value).children {
        if child.label == "id", let id = child.value as? Int { return id }
        if let id = carriedID(child.value) { return id }
    }
    return nil
}

// MARK: - The table's checks

struct EffectPrivilegeTableAcceptanceTests {
    // MARK: Completeness

    @Test func theTableHasFiftyThreeCases() {
        #expect(EffectCase.allCases.count == 53)
        #expect(EffectTable.rows.count == 60)
    }

    @Test func everyCaseHasARow() {
        let named = Set(EffectTable.rows.map { EffectCase($0.effect) })
        let missing = EffectCase.allCases.filter { !named.contains($0) }
        #expect(missing.isEmpty, "cases with no row: \(missing.map(\.rawValue))")
        // Only the cases whose payload decides something have more than one row.
        let repeated = Dictionary(grouping: EffectTable.rows, by: { EffectCase($0.effect) }).filter { $0.value.count > 1 }.keys
        #expect(Set(repeated) == [.startRefine, .report])
    }

    @Test func rowsAreNamedForTheirEffect() {
        for row in EffectTable.rows {
            #expect(EffectCase(row.effect).rawValue == String(String(describing: row.effect).prefix { $0 != "(" }), "\(row.label)")
        }
    }

    @Test(arguments: EffectTable.rows)
    func theIdColumnIsTheEffectsOwn(_ row: EffectRow) {
        #expect(row.id == carriedID(row.effect))
    }

    /// The rule #303 broke: a privileged effect that carries a request id must hand it back when refused, else the
    /// request stays pending. The one exception is pinned in its row.
    @Test(arguments: EffectTable.rows)
    func aRefusedRequestIsHandedBack(_ row: EffectRow) {
        #expect(row.privileged == (row.refused != .never), "\(row.label)")
        #expect(row.privileged == (row.check != .none), "\(row.label)")
        if row.privileged, let id = row.id, EffectCase(row.effect) != .report {
            #expect(row.refused.handsBack == id, "\(row.label)")
        }
    }

    // MARK: The production code against the table

    @Test(arguments: EffectTable.rows)
    func privilegeIsAsTheTableSays(_ row: EffectRow) {
        #expect(ComposerSession.isPrivileged(row.effect) == row.privileged)
    }

    @Test(arguments: EffectTable.rows)
    func takingTheForegroundIsAsTheTableSays(_ row: EffectRow) {
        #expect(ComposerSession.takesForeground(row.effect) == row.foreground)
    }

    /// An untrusted client (and one in an AppContainer), whatever the origin: a privileged effect only gets the notice,
    /// with no `allowForeground`; the rest are done.
    @Test(arguments: EffectTable.rows)
    func anUntrustedClientGetsNoPrivilegedEffect(_ row: EffectRow) {
        for peer in [WirePeer.untrustedClient, .sandboxedClient] {
            for origin in [ComposerSession.Origin.key, .click, .async] {
                let rig = Rig(peer)
                let outputs = rig.map([row.effect], from: origin)
                let kind = ComposerSession.kind(of: row.effect)
                let notice = "sid 1: notice \(ComposerSession.untrustedNotice)"
                if row.privileged {
                    #expect(rig.performed == [notice], "\(row.label) from \(origin)")
                    #expect(!outputs.contains(.allowForeground), "\(row.label) from \(origin)")
                } else {
                    #expect(!rig.performed.contains(notice), "\(row.label) from \(origin)")
                    if row.route == .host, EffectCase(row.effect) != .notice {
                        #expect(rig.performed == ["sid 1: \(kind)"], "\(row.label) from \(origin)")
                    }
                }
            }
        }
    }

    /// A trusted client: everything is done; `allowForeground` comes first exactly for the effects that take the
    /// foreground, and only for a client that asked for it.
    @Test(arguments: EffectTable.rows)
    func aTrustedClientInTheForegroundGetsEverything(_ row: EffectRow) {
        for allows in [true, false] {
            let rig = Rig(.trustedClient, foreground: true, allowsForeground: allows)
            let outputs = rig.map([row.effect], from: .key)
            #expect(outputs.contains(.allowForeground) == (allows && row.foreground), "\(row.label), allows: \(allows)")
            if row.foreground, allows { #expect(outputs.first == .allowForeground, "\(row.label)") }
            if row.route == .host, EffectCase(row.effect) != .notice {
                #expect(rig.performed == ["sid 1: \(ComposerSession.kind(of: row.effect))"], "\(row.label)")
            } else if row.route == .output {
                #expect(rig.performed.isEmpty, "\(row.label): \(rig.performed)")
            }
        }
    }

    /// A trusted client whose window isn't in front: the check column. From a key every privileged effect is refused;
    /// from a click in the engine's panel or later work only the delayed window read is.
    @Test(arguments: EffectTable.rows)
    func aTrustedClientInTheBackground(_ row: EffectRow) {
        let refusedNotice = "sid 1: notice \(ComposerSession.backgroundNotice)"
        for origin in [ComposerSession.Origin.key, .click, .async] {
            let rig = Rig(.trustedClient, foreground: false)
            let outputs = rig.map([row.effect], from: origin)
            let refused = switch row.check {
            case .none: false
            case .fromAKey: origin == .key
            case .always: true
            }
            #expect(rig.performed.contains(refusedNotice) == refused, "\(row.label) from \(origin): \(rig.performed)")
            if refused {
                #expect(rig.performed == [refusedNotice], "\(row.label) from \(origin)")
                #expect(!outputs.contains(.allowForeground), "\(row.label) from \(origin)")
            }
        }
    }

    /// From a key, the foreground is asked once for all the key's effects, not once per effect.
    @Test func theForegroundIsAskedOncePerKey() {
        final class CountingHost: WireHost, @unchecked Sendable {
            var asked = 0
            var performed: [String] = []
            func perform(_ effect: Composer.Effect, in session: ComposerSession) { performed.append(ComposerSession.kind(of: effect)) }
            func panel(shown: Bool, in session: ComposerSession) {}
            func ownsForeground(_ peer: WirePeer) -> Bool {
                asked += 1
                return true
            }
        }
        let host = CountingHost()
        let composer = Composer(engine: LatinEngine(), actionKey: .enter)
        let session = ComposerSession(sid: 1, field: GoldenWriter.notepad, peer: .trustedClient, composer: composer, host: host,
                                      allowsForeground: false, enqueue: { $0() })
        _ = session.map([.copy("a"), .saveNote(text: "b"), .openSettings], from: .key)
        #expect(host.asked == 1)
        #expect(host.performed == ["copy", "saveNote", "openSettings"])
    }
}

// MARK: - The 13 refusal paths

/// Each privileged effect that carries a request (`ComposerSession.refuse`): nine hand it back as a failure
/// (`Composer.fail`), four through their own completion. Each is started the way the user starts it, in a real Composer.
enum RefusalPath: String, CaseIterable, Sendable {
    case startCommand, search, listAgents, previewReminder, startRun, startScript, reask, startPlan, startRefine
    case readClipboard, readFrontContext, recognizeText, startVoice

    /// Sets the Composer up, then does the user's act that starts the request: that act's effects.
    func start(_ c: Composer) -> [Composer.Effect] {
        switch self {
        case .startCommand: return type("@question hi\r", c)
        case .search: return type("@open notes\r", c)
        case .listAgents: return type("@tas\t\r", c)
        case .previewReminder: return type("@reminder call Alex\r", c)
        case .startRun: return type("@js 1+1\r", c)
        case .startScript:
            c.commands = Command.catalog([], scripts: [ScriptCommand(file: URL(fileURLWithPath: "/tmp/effect-table/uuid.sh"),
                                                                     name: "uuid", input: .none)])
            return type("@uuid\r", c)
        case .reask:
            var history = QuestionHistory()
            history.record(Sample.entry)
            c.questionHistory = history
            _ = type("@question\t", c)
            _ = type("1", c)
            return c.reaskQuestion()
        case .startPlan: return type("@question hi @js 1+1\r", c)
        case .startRefine:
            _ = type("@improve hi\r", c)
            guard case let .translating(id) = c.phase else { return [] }
            _ = c.receive(ConversionResult(versions: [CandidateLine("```drafts\nHello\n---\nHi there\n```")]), isFinal: true, id: id)
            return type("shorter\r", c)
        case .readClipboard:
            _ = type("@question hi", c)
            return c.pasteAnywhere(nil) ?? []
        case .readFrontContext:
            c.readsFrontContext = { true }
            return type("@improve this?", c)
        case .recognizeText:
            _ = type("@question hi", c)
            return c.pasteScreenshot(Data([0x89, 0x50, 0x4E, 0x47]))
        case .startVoice:
            _ = type("@question hi", c)
            return c.startVoice()
        }
    }

    /// The request's effect among `effects`.
    func request(in effects: [Composer.Effect]) -> Composer.Effect? {
        effects.first { EffectCase($0).rawValue == rawValue }
    }

    /// The Composer's completion for request `id`, as the host calls it when the request ends: what it does is how we
    /// see whether the request still waits (a request already handed back gives nothing).
    func complete(_ c: Composer, id: Int) -> [Composer.Effect] {
        switch self {
        case .startCommand, .search, .listAgents, .previewReminder, .startRun, .startScript, .reask, .startPlan, .startRefine:
            return c.fail("probe", id: id)
        case .readClipboard: return c.pasted("probe", id: id)
        case .readFrontContext: return c.frontContextFailed("probe", id: id)
        case .recognizeText: return c.recognitionFailed("probe", id: id)
        case .startVoice: return c.voiceFailed("probe", id: id)
        }
    }

    /// What the host is asked to do (the request's own effects and the refusal's), and the Composer's phase after it, for
    /// a refusal with `notice`.
    func produces(notice: String, _ c: Composer) -> (performed: [String], phase: Composer.Phase) {
        switch self {
        case .startCommand, .search, .previewReminder, .startRun, .startScript, .reask:
            return (["notice \(notice)", "commandUsed"], .failed(notice))
        case .startPlan:  // the outer command and the one inside: both counted as used
            return (["notice \(notice)", "commandUsed", "commandUsed"], .failed(notice))
        case .listAgents:
            return (["notice \(notice)", "commandUsed"], .failed(notice))
        case .startRefine:  // back on the answers shown
            return (["notice \(notice)"], .choosing)
        case .readClipboard:
            // SUSPICIOUS: the refusal hands back "no clipboard" (`pasted(nil)`), whose own notice ("No text on the
            // clipboard to use") follows and replaces the refusal's: the user is told the clipboard is empty.
            return (["notice \(notice)", "notice \(c.messages.nothingToPaste)"], .drafting)
        case .recognizeText, .startVoice:
            // The completion repeats the notice it is given: shown twice (harmless, the same text).
            return (["notice \(notice)", "notice \(notice)"], .drafting)
        case .readFrontContext:  // "this?" first armed a typing pause, which isn't privileged
            return (["frontPause", "notice \(notice)", "notice \(notice)"], .drafting)
        }
    }

    /// Its refusal, as the table's `refused` column names it.
    func refusal(id: Int) -> Refusal {
        switch self {
        case .startCommand, .search, .listAgents, .previewReminder, .startRun, .startScript, .reask, .startPlan, .startRefine:
            return .fail(id: id)
        case .readClipboard: return .pasted(id: id)
        case .readFrontContext: return .frontContextFailed(id: id)
        case .recognizeText: return .recognitionFailed(id: id)
        case .startVoice: return .voiceFailed(id: id)
        }
    }

    private func type(_ text: String, _ c: Composer) -> [Composer.Effect] {
        var effects: [Composer.Effect] = []
        for ch in text {
            let event = switch ch {
            case "@": KeyEvent(keyCode: 0x13, characters: "@", charactersIgnoringModifiers: "@", modifiers: .shift)
            case "\t": KeyEvent(keyCode: VirtualKey.tab, characters: "\t")
            case "\r": KeyEvent(keyCode: VirtualKey.returnKey, characters: "\r")
            case " ": KeyEvent(keyCode: VirtualKey.space, characters: " ")
            default: KeyEvent(keyCode: 0, characters: String(ch))
            }
            effects += c.handleKeyDown(event).effects
        }
        return effects
    }
}

/// Who asks: the three ways it goes.
enum Asker: String, CaseIterable, Sendable {
    /// An untrusted client: refused, whatever the origin.
    case untrusted
    /// A trusted client whose window isn't in front, from a key: refused.
    case inTheBackground
    /// A trusted client in front: done (the control: the request still waits for the host).
    case trustedInFront

    func rig() -> Rig {
        switch self {
        case .untrusted: Rig(.untrustedClient)
        case .inTheBackground: Rig(.trustedClient, foreground: false)
        case .trustedInFront: Rig(.trustedClient)
        }
    }

    var notice: String? {
        switch self {
        case .untrusted: ComposerSession.untrustedNotice
        case .inTheBackground: ComposerSession.backgroundNotice
        case .trustedInFront: nil
        }
    }
}

extension EffectPrivilegeTableAcceptanceTests {
    @Test func thereAreThirteenRefusalPathsAndTheTableHasEach() {
        #expect(RefusalPath.allCases.count == 13)
        let handingBack = Set(EffectTable.rows.filter { $0.refused.handsBack != nil }.map { EffectCase($0.effect).rawValue })
        #expect(handingBack == Set(RefusalPath.allCases.map(\.rawValue)))
        for path in RefusalPath.allCases {
            for row in EffectTable.rows where EffectCase(row.effect).rawValue == path.rawValue && row.privileged {
                #expect(row.refused == path.refusal(id: row.id ?? -1), "\(row.label)")
            }
        }
    }

    @Test(arguments: RefusalPath.allCases, Asker.allCases)
    func aRefusedRequestEnds(_ path: RefusalPath, _ asker: Asker) throws {
        try Features.$frontContextInTests.withValue(true) {
            let rig = asker.rig()
            let effects = path.start(rig.composer)
            let request = try #require(path.request(in: effects), "\(path) not started: \(effects)")
            let id = try #require(carriedID(request))
            let outputs = rig.map(effects, from: .key)
            let kind = "sid 1: \(path.rawValue)"
            if let notice = asker.notice {
                #expect(!rig.performed.contains(kind), "\(rig.performed)")
                #expect(rig.performed.contains("sid 1: notice \(notice)"), "\(rig.performed)")
                // Handed back: the request no longer waits.
                #expect(path.complete(rig.composer, id: id).isEmpty, "\(path): still pending after the refusal")
                // What the refusal produces: the host's log, the outputs, where the Composer is.
                let produced = path.produces(notice: notice, rig.composer)
                #expect(rig.performed == produced.performed.map { "sid 1: \($0)" })
                #expect(outputs == [.panel(shown: true)])
                #expect(rig.composer.phase == produced.phase)
            } else {
                #expect(rig.performed.contains(kind), "\(rig.performed)")
                #expect(!path.complete(rig.composer, id: id).isEmpty, "\(path): not pending while the host runs it")
            }
        }
    }
}

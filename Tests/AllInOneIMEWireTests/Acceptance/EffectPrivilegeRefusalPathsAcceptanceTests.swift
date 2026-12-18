@testable import AllInOneIMECore
@testable import AllInOneIMEWire
import Foundation
import Testing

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

/// The table's `refused` column (`EffectPrivilegeTable.swift`) for the requests: each refused one is handed back to a
/// real Composer and ends, whoever is refused it.
struct EffectPrivilegeRefusalPathsAcceptanceTests {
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
                // Done exactly: the host is handed the act's effects for it as the Composer made them, in order, the
                // request with its own id.
                #expect(rig.host.delivered == effects.filter { EffectTable.route(of: $0) == .host }, "\(path)")
                #expect(rig.host.delivered.filter { carriedID($0) == id } == [request], "\(path)")
                #expect(!path.complete(rig.composer, id: id).isEmpty, "\(path): not pending while the host runs it")
            }
        }
    }
}

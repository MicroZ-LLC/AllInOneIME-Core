@testable import AllInOneIMECore
@testable import AllInOneIMEWire
import Foundation
import Testing

enum RefusalPath: String, CaseIterable, Sendable {
    case startCommand, search, listAgents, previewReminder, startRun, startScript, reask, startPlan, startRefine
    case readClipboard, readFrontContext, recognizeText, startVoice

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

    func request(in effects: [Composer.Effect]) -> Composer.Effect? {
        effects.first { EffectCase($0).rawValue == rawValue }
    }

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

    func produces(notice: String, _ c: Composer) -> (performed: [String], phase: Composer.Phase) {
        switch self {
        case .startCommand, .search, .previewReminder, .startRun, .startScript, .reask:
            return (["notice \(notice)", "commandUsed"], .failed(notice))
        case .startPlan:
            return (["notice \(notice)", "commandUsed", "commandUsed"], .failed(notice))
        case .listAgents:
            return (["notice \(notice)", "commandUsed"], .failed(notice))
        case .startRefine:
            return (["notice \(notice)"], .choosing)
        case .readClipboard:
            return (["notice \(notice)", "notice \(c.messages.nothingToPaste)"], .drafting)
        case .recognizeText, .startVoice:
            return (["notice \(notice)", "notice \(notice)"], .drafting)
        case .readFrontContext:
            return (["frontPause", "notice \(notice)", "notice \(notice)"], .drafting)
        }
    }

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

    private func type(_ text: String, _ c: Composer) -> [Composer.Effect] { c.typeKeys(text) }
}

enum Asker: String, CaseIterable, Sendable {
    case untrusted
    case inTheBackground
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
                #expect(path.complete(rig.composer, id: id).isEmpty, "\(path): still pending after the refusal")
                let produced = path.produces(notice: notice, rig.composer)
                #expect(rig.performed == produced.performed.map { "sid 1: \($0)" })
                #expect(outputs == [.panel(shown: true)])
                #expect(rig.composer.phase == produced.phase)
            } else {
                #expect(rig.performed.contains(kind), "\(rig.performed)")
                #expect(rig.host.delivered == effects.filter { EffectTable.route(of: $0) == .host }, "\(path)")
                #expect(rig.host.delivered.filter { carriedID($0) == id } == [request], "\(path)")
                #expect(!path.complete(rig.composer, id: id).isEmpty, "\(path): not pending while the host runs it")
            }
        }
    }
}

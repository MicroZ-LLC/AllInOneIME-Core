import AllInOneIMECore
import Foundation

extension ComposerSession {
    func refusal(of effect: Composer.Effect, from origin: Origin) -> String? {
        guard Self.isPrivileged(effect) else { return nil }
        if !peer.trusted { return host.worded(Self.untrustedNotice, in: self) }
        if origin == .key {
            if !typedInForeground { return host.worded(Self.backgroundNotice, in: self) }
        } else if case .readFrontContext = effect, !host.ownsForeground(peer) {
            return host.worded(Self.backgroundNotice, in: self)
        }
        return nil
    }

    func refuse(_ effect: Composer.Effect, _ notice: String, from origin: Origin) -> [Output] {
        log("session \(sid): refused \(Self.kind(of: effect)) (\(peer.trusted ? "not in the foreground" : "untrusted client"))")
        host.perform(.notice(notice), in: self)
        switch effect {
        case let .startCommand(_, _, id), let .search(_, id), let .listAgents(id), let .previewReminder(_, id),
            let .startRun(_, _, id), let .startScript(_, _, _, id, _), let .reask(_, _, id), let .startPlan(_, _, id),
            let .startRefine(_, id):
            return map(composer.fail(notice, id: id), from: origin)
        case let .readClipboard(id):
            return map(composer.pasted(nil, id: id), from: origin)
        case let .readFrontContext(id):
            return map(composer.frontContextFailed(notice, id: id), from: origin)
        case let .recognizeText(_, id):
            return map(composer.recognitionFailed(notice, id: id), from: origin)
        case let .startVoice(id, _):
            return map(composer.voiceFailed(notice, id: id), from: origin)
        case let .report(.send(report, id)):
            return map(composer.reportRefused(report, id: id), from: origin)
        default:
            return []
        }
    }

    static func isPrivileged(_ effect: Composer.Effect) -> Bool {
        switch effect {
        case let .startRefine(refinement, _):
            return isConversationRound(refinement)
        case .startCommand, .search, .open, .openLink, .runInTerminal, .continueInClaudeCode, .continueInAgent, .continueInCodex,
            .continueClaudeSession, .launchInTerminal, .startBackgroundAgent, .listAgents, .openSettings, .openSettingsAt, .saveNote,
            .previewReminder, .addReminder, .startRun, .startScript, .startBackgroundScript, .sendMessage,
            .rememberQuestion, .reask, .startPlan, .copy, .copyWeekStatsImage, .lockKeyboard, .readClipboard, .readFrontContext,
            .recognizeText, .startVoice, .armVoice, .report:
            return true
        case .updateMarkedText, .commit, .commitAfterKey, .replaceSelection, .typeOut, .startConversion,
            .detachScript, .refreshList, .commandUsed, .candidateRemoved, .frontPause, .cancelConversion, .showPanel,
            .hidePanel, .notice, .inputLanguageChanged, .stopVoice, .cancelVoice, .startTranslateMode, .moveCaret:
            return false
        }
    }

    static func isConversationRound(_ refinement: Refinement) -> Bool {
        switch refinement.request {
        case .writing: return true
        case let .command(command, _): return command == .question || command.isAICommand
        }
    }

    static func takesForeground(_ effect: Composer.Effect) -> Bool {
        switch effect {
        case .open, .openLink, .runInTerminal, .continueInClaudeCode, .continueInAgent, .continueInCodex, .continueClaudeSession,
            .launchInTerminal, .openSettings, .openSettingsAt:
            return true
        default:
            return false
        }
    }

    public static func kind(of effect: Composer.Effect) -> String {
        String(String(describing: effect).prefix { $0 != "(" })
    }
}

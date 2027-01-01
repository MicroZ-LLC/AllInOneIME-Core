import AllInOneIMECore
import Foundation

extension ComposerSession {
    func takes(_ effect: Composer.Effect) -> Bool {
        if let refusal = refusal(of: effect) {
            if holdsKey, case .armVoice = effect { return peer.trusted }
            refuse(effect, refusal)
            return true
        }
        if allowsForeground, Self.takesForeground(effect) { givesForeground = true }
        return !Self.writes(effect) && host.takes(effect, in: self)
    }

    var followsTyping: Bool { peer.trusted && (origin == .key ? typedInForeground : host.ownsForeground(peer)) }

    private func refusal(of effect: Composer.Effect) -> String? {
        guard Self.isPrivileged(effect) else { return nil }
        if !peer.trusted { return host.worded(Self.untrustedNotice, in: self) }
        if origin == .key {
            if !typedInForeground { return host.worded(Self.backgroundNotice, in: self) }
        } else if case .readFrontContext = effect, !host.ownsForeground(peer) {
            return host.worded(Self.backgroundNotice, in: self)
        }
        return nil
    }

    private func refuse(_ effect: Composer.Effect, _ notice: String) {
        log("session \(sid): refused \(Self.kind(of: effect)) (\(peer.trusted ? "not in the foreground" : "untrusted client"))")
        _ = input.apply([.notice(notice)] + refused(effect, notice))
    }

    private func refused(_ effect: Composer.Effect, _ notice: String) -> [Composer.Effect] {
        switch effect {
        case let .startCommand(_, _, id), let .search(_, id), let .listAgents(id), let .previewReminder(_, id),
            let .startRun(_, _, id), let .startScript(_, _, _, id, _), let .reask(_, _, id), let .startPlan(_, _, id),
            let .startRefine(_, id):
            composer.fail(notice, id: id)
        case let .readClipboard(id): composer.pasted(nil, id: id)
        case let .readFrontContext(id): composer.frontContextFailed(notice, id: id)
        case let .recognizeText(_, id): composer.recognitionFailed(notice, id: id)
        case let .startVoice(id, _): composer.voiceFailed(notice, id: id)
        case let .report(.send(report, id)): composer.reportRefused(report, id: id)
        default: []
        }
    }

    static func writes(_ effect: Composer.Effect) -> Bool {
        switch effect {
        case .updateMarkedText, .commit, .commitAfterKey, .replaceSelection, .typeOut, .moveCaret, .showPanel, .hidePanel: true
        default: false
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

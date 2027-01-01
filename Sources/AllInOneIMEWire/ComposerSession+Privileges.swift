import AllInOneIMECore
import Foundation

extension ComposerSession {
    static func isPrivileged(_ effect: Composer.Effect) -> Bool {
        switch effect {
        case let .startRefine(refinement, _):
            return isConversationRound(refinement)
        case .startCommand, .search, .open, .openLink, .runInTerminal, .continueInClaudeCode, .continueInAgent, .continueInCodex,
            .continueClaudeSession, .launchInTerminal, .startBackgroundAgent, .listAgents, .openSettings, .openSettingsAt, .saveNote,
            .previewReminder, .addReminder, .startRun, .startScript, .startBackgroundScript, .sendMessage,
            .rememberQuestion, .reask, .startPlan, .copy, .copyWeekStatsImage, .readClipboard, .readFrontContext,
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

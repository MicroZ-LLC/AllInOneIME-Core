import Foundation

extension InputSession {
    func saved(_ outcome: SaveOutcome) {
        guard outcome.fieldSession == fieldSession else {
            let (notice, long, copy) = outcome.elsewhere
            if let copy { emit(.copy(copy)) }
            emit(.noticeElsewhere(notice, long: long, endingHere: outcome.progress))
            return
        }
        switch outcome.result {
        case let .saved(notice):
            say(notice, lasting: outcome.noticeLasts)
        case let .promiseNotAdded(reason):
            say(reason, long: true)
        case let .failed(reason, command, text, needsTheUser):
            if let effects = composer.restoreDraft(command, text: text) {
                perform(effects)
                if needsTheUser { emit(.copy(text)) }
                say(needsTheUser ? tr("原文也复制到了剪贴板。", "The text is on the clipboard too. ") + reason : reason, long: needsTheUser)
            } else {
                let (notice, long, copy) = outcome.elsewhere
                if let copy { emit(.copy(copy)) }
                say(notice, long: long)
            }
        }
    }
}

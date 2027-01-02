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

    func saveToNotes(_ text: String) {
        let destination = services.noteDestination(services.loadSettings().notes)
        let name = destination.nameAtOnce
        if destination.leavesDevice, nothingLeavesDevice() {
            log.notice("@note: not sent to Notion while secure input is on")
            if let effects = composer.restoreDraft(.note, text: text) { perform(effects) } else { emit(.copy(text)) }
            say(composer.messages.secureInputNote)
            return
        }
        log.notice("@note: saving \(text.count) chars to \(String(describing: type(of: destination)))")
        let zhName = UIText.afterChineseWord(name)
        let progress = tr("正在存到\(zhName)…", "Saving to \(name)…")
        say(progress, lasting: Self.progressNoticeLimit)
        tasks.saveNote(
            NoteDraft(text: text), to: destination, progress: progress, fieldSession: fieldSession, saved: services.noteSaved,
            needsTheUser: services.needsTheUser, errorKind: errorKinds)
    }
}

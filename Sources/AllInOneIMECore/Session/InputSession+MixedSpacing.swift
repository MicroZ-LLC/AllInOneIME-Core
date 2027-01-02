import Foundation

struct MixedSpacingMessages {
    let words: InterfaceWords

    init(language: String) { words = InterfaceWords(language: language) }

    func told(_ change: MixedSpacingHabit.Change) -> String {
        switch change {
        case .started: words.tr("中英文之间以后自动加空格", "Now adding spaces between Chinese and English")
        case .stopped: words.tr("中英文之间不再自动加空格", "Stopped adding spaces between Chinese and English")
        }
    }
}

extension InputSession {
    var mixedSpacingApplies: Bool {
        !secureInputActive() && passwordField != .yes && !field.secure && !field.terminal
            && !EnglishWords.isRemote(field.app) && !PasswordManagers.contains(field.app) && !CodeEditors.contains(field.app)
            && !composer.coding && composer.input == .language(.chinese) && composer.pinyinScheme.isPinyin
    }

    func wantsMixedSpace(_ picked: String) -> Bool {
        guard mixedSpacingApplies, services.learned.spacesMixedText, !autoLanguage.mixed.refusedHere else { return false }
        guard !composer.draft.isEmpty || composer.isLevelTwo else {
            guard let before = autoLanguage.caretText.before else { return false }
            return MixedSpacing.isEdge(before: before, afterEnglishPick: autoLanguage.mixed.afterEnglishPick, picked: picked)
        }
        let before = composer.textBeforeTyping
        let last = englishWords?.mixed.lastPick
        let afterEnglishPick = last.map { MixedSpacing.isEnglishCandidate($0) && before?.hasSuffix($0) == true } ?? false
        return MixedSpacing.isEdge(before: before, afterEnglishPick: afterEnglishPick, picked: picked)
    }

    func followMixedSpacing(_ inserted: String) {
        let commit = englishWords?.mixed.takeCommit()
        guard mixedSpacingApplies else { return autoLanguage.mixed.moved() }
        let before = autoLanguage.caretText.before
        let seen = autoLanguage.mixed.put(
            inserted, picked: commit?.picked ?? false, spaceAdded: commit?.spaced ?? false,
            before: before)
        guard before != nil, !field.keepsNothing, let seen, let change = services.learned.mixedSpacing(seen) else { return }
        perform([.notice(MixedSpacingMessages(language: UIText.language).told(change))])
    }
}

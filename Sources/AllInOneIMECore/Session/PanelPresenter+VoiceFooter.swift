import Foundation

extension PanelPresenter {
    func listeningFooter(_ composer: Composer) -> String {
        let voice = terms.voiceKey
        let run = composer.draftCommand == nil ? nil : runNowKey(composer)
        if composer.listensHandsFree, let toggle = composer.modifierRoles.voiceToggle {
            let pair = Composer.Messages.voicePair(t, terms, toggle)
            guard let run else { return t.tr("再按 \(pair) 结束 · Esc 取消", "Press \(pair) again to stop · Esc cancel") }
            return t.tr("再按 \(pair) 结束 · \(run) 直接执行 · Esc 取消", "Press \(pair) again to stop · \(run) run now · Esc cancel")
        }
        guard terms.voiceKeyHasSide else {
            guard let run else { return t.tr("松开 \(voice) 结束 · Esc 取消", "Release \(voice) to stop · Esc cancel") }
            return t.tr("松开 \(voice) 结束 · \(run) 直接执行 · Esc 取消", "Release \(voice) to stop · \(run) run now · Esc cancel")
        }
        guard let run else { return t.tr("松开右 \(voice) 结束 · Esc 取消", "Release right \(voice) to stop · Esc cancel") }
        return t.tr("松开右 \(voice) 结束 · \(run) 直接执行 · Esc 取消", "Release right \(voice) to stop · \(run) run now · Esc cancel")
    }

    private func runNowKey(_ composer: Composer) -> String? {
        let key = composer.actionKey, roles = composer.modifierRoles
        if composer.listensHandsFree { return t.name(key, terms: terms) }
        switch key {
        case .enter: return terms.enter
        case .optionSpace where roles.voiceHold.modifierKind == roles.actionTap: return t.tr("空格", "Space")
        case .optionSpace where roles.voiceHold.modifierKind == nil: return t.name(key, terms: terms)
        case .optionSpace, .optionTap, .space, .shortcut: return nil
        }
    }
}

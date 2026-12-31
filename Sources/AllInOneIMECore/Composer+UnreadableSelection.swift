import Foundation

extension Composer {
    private func selectionIsUnreadable(for command: Command) -> Bool {
        selectionInTheWay && !selectionPending && Self.usesSelection(command)
            && !(command.usesAI && aiRefusal() != nil) && selectionNeedsPermission()
    }

    func nothingToWorkOn(for command: Command) -> String {
        selectionIsUnreadable(for: command) ? messages.allowReadingSelection : messages.typeAfterCommand
    }

    func unreadableSelectionTold(for command: Command) -> [Effect] {
        selectionIsUnreadable(for: command) ? [.notice(messages.allowReadingSelection)] : []
    }
}

extension Composer.Messages {
    var allowReadingSelection: String {
        InterfaceWords(language: language).tr(
            "读不到选中的文字：请在系统设置 → 隐私与安全性 → 辅助功能里允许 AllInOneIME",
            "Can't read the selected text: allow AllInOneIME in System Settings → Privacy & Security → Accessibility")
    }
}

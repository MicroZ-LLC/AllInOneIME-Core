extension PanelPresenter {
    func tasksFooter(for composer: Composer) -> (footer: String, hints: [PanelModel.Hint]) {
        let (enter, copy) = (terms.enter, terms.copy)
        let copies = PanelModel.Hint(copy, t.tr("复制回复", "copy the reply"))
        if goesBack(composer) {
            return (
                t.tr(
                    "\(enter) 回到原处 · 数字选择 · \(copy) 复制回复 · Esc 返回",
                    "\(enter) go back to where you asked · digits pick · \(copy) copy the reply · Esc back"),
                [PanelModel.Hint(enter, t.tr("回到原处", "go back to where you asked")), copies]
            )
        }
        let footer =
            terms.terminal == .terminalApp
            ? t.tr(
                "\(enter) 在终端打开 · 数字选择 · \(copy) 复制回复 · Esc 返回",
                "\(enter) open in Terminal · digits pick · \(copy) copy the reply · Esc back")
            : t.tr(
                "\(enter) 在终端打开 · 数字选择 · \(copy) 复制回复 · Esc 返回",
                "\(enter) open in a terminal · digits pick · \(copy) copy the reply · Esc back")
        return (footer, [PanelModel.Hint(enter, t.tr("打开", "open")), copies])
    }

    private func goesBack(_ composer: Composer) -> Bool {
        guard composer.choices.indices.contains(composer.highlighted),
            case let .file(path) = composer.choices[composer.highlighted].kind
        else { return false }
        return composer.searchResults.first { $0.path == path }?.goesBack == true
    }
}

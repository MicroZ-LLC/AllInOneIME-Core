import Foundation

extension PanelPresenter {
    func chatFooters(savedAnswer: Bool, pick: String) -> (composing: String, handoff: String, idle: String) {
        let copy = terms.copy, enter = terms.enter, shiftEnter = terms.shiftEnter
        guard savedAnswer else {
            return (
                t.tr("空格 选词 · \(enter) 追问 · \(shiftEnter) 上屏 · Esc 关闭", "Space picks · \(enter) ask · \(shiftEnter) insert · Esc close"),
                t.tr(
                    " · \(shiftEnter) 上屏 · \(pick) 选 · \(copy) 复制 · Esc 关闭",
                    " · \(shiftEnter) insert · \(pick) pick · \(copy) copy · Esc close"),
                t.tr(
                    "\(enter) 追问 · \(shiftEnter) 上屏 · \(pick) 选 · Esc 关闭", "\(enter) ask · \(shiftEnter) insert · \(pick) pick · Esc close")
            )
        }
        return (
            t.tr(
                "空格 选词 · \(enter) 追问 · \(shiftEnter) 上屏答案 · Esc 返回",
                "Space picks · \(enter) ask · \(shiftEnter) insert the answer · Esc back"),
            t.tr(
                " · \(shiftEnter) 上屏 · \(pick) 选 · \(copy) 复制 · Esc 返回", " · \(shiftEnter) insert · \(pick) pick · \(copy) copy · Esc back"),
            t.tr(
                "\(enter) 追问 · \(shiftEnter) 上屏 · \(pick) 选 · \(copy) 复制 · Esc 返回",
                "\(enter) ask · \(shiftEnter) insert · \(pick) pick · \(copy) copy · Esc back")
        )
    }

    func chatSelectionFooter(_ composer: Composer) -> String? {
        let copy = terms.copy, shiftEnter = terms.shiftEnter
        if composer.chatSelection != nil {
            return t.tr(
                "\(copy) 复制 · \(shiftEnter) 放进选中的部分 · Esc 取消选中",
                "\(copy) copy · \(shiftEnter) insert the selection · Esc deselect")
        }
        guard composer.refineSelection != nil else { return nil }
        let cut = terms.command("X"), undo = terms.command("Z")
        return t.tr("\(copy) 复制 · \(cut) 剪切 · \(undo) 撤销 · Esc 取消选中", "\(copy) copy · \(cut) cut · \(undo) undo · Esc deselect")
    }

    func numbered(_ rows: [PanelModel.Row]) -> [PanelModel.Row] {
        rows.enumerated().map { place, row in
            var row = row
            row.label = config.keyHints && place < 9 ? String(place + 1) : ""
            return row
        }
    }

    func numbered(_ choices: [PanelModel.Handoff.Choice]) -> [PanelModel.Handoff.Choice] {
        choices.enumerated().map { place, choice in
            PanelModel.Handoff.Choice(shortcut: config.keyHints && place < 9 ? String(place + 1) : "", name: choice.name)
        }
    }

    var pickByNumber: String { terms.name(terms.roles.pick) + "+" + t.tr("数字", "number") }

    var modeTranslatingFooter: String {
        let shiftEnter = terms.shiftEnter
        return t.tr("翻译中… · \(shiftEnter) 原样上屏 · Esc 停止，草稿保留", "Translating… · \(shiftEnter) insert as typed · Esc stop, draft kept")
    }
}

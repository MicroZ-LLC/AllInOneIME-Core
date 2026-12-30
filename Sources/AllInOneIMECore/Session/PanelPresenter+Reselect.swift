import Foundation

extension PanelPresenter {
    func reselectRow(_ row: ReselectRow) -> PanelModel.Row {
        typealias Row = PanelModel.Row
        let icon = IconToken(.scriptInsert, color: .blue)
        switch row {
        case let .homophone(found):
            return Row(
                label: "", text: found.text, comment: found.shownSpelling, kind: .candidate, icon: icon, action: t.tr("替换", "replace"))
        case .more:
            return Row(
                label: "", text: t.tr("更多同音词和近音词", "More words that sound alike"), comment: "", kind: .candidate, icon: icon,
                action: t.tr("选择", "choose"))
        case .words:
            return Row(
                label: "", text: t.tr("重选里面的词", "Pick a word again"), comment: "", kind: .candidate, icon: icon,
                action: t.tr("选择", "choose"))
        case .characters:
            return Row(
                label: "", text: t.tr("只改其中一个字", "Change one character"), comment: "", kind: .candidate, icon: icon,
                action: t.tr("选择", "choose"))
        case let .piece(_, word):
            return Row(label: "", text: word, comment: "", kind: .candidate, icon: icon, action: t.tr("选择", "choose"))
        case let .putBack(text):
            return Row(
                label: "", text: t.tr("改好了：\(text)", "Done: \(text)"), comment: "", kind: .candidate, icon: icon,
                action: t.tr("替换", "replace"))
        }
    }
}

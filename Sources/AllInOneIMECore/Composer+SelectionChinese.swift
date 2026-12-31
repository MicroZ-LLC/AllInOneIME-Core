import Foundation

public struct SelectionChinese {
    public var convert: (String) -> String? = { _ in nil }
    var read: (selected: String, chinese: String?)?

    public init() {}

    mutating func chinese(for selected: String) -> String? {
        if let read, read.selected == selected { return read.chinese }
        let chinese = convert(selected)
        read = (selected, chinese)
        return chinese
    }
}

extension Composer {
    func chineseFirst(_ rows: [OneAt.Action], text: String, letters: String?) -> [OneAt.Action] {
        guard text.isEmpty, letters == nil, selectionFits, let selected = selection?.text,
            let chinese = selectionChinese.chinese(for: selected)
        else { return rows }
        return [.chinese(chinese)] + rows
    }

    func replaceSelection(with chinese: String) -> [Effect] {
        guard let selected = selection?.text else { return [] }
        return finish(committing: PinyinSelection.keepingBlanks(of: selected, around: chinese), selection: .replaced)
    }
}

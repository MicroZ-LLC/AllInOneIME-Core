import Foundation

extension Composer {
    static func movesOnto(_ choice: Choice) -> Bool {
        if case let .item(item) = choice.kind { return item.valid }
        return true
    }

    func moveHighlight(by delta: Int) -> [Effect] {
        if isQuestionChat { return moveChatHighlight(by: delta) }
        let all = choices, count = all.count
        guard count > 0 else { return [] }
        let anyRow = !all.contains(where: Self.movesOnto)
        var index = min(highlighted(in: all), count - 1)
        repeat { index = (index + delta + count) % count } while !anyRow && !Self.movesOnto(all[index])
        highlightOverride = index
        choicesTop = choicesFirstShown
        return [.showPanel]
    }

    func turnChoicesPage(by step: Int) -> [Effect] {
        let all = choices
        guard let next = ListPage.turned(step, first: choicesFirstShown, count: all.count) else { return [] }
        highlightOverride = ListPage.window(first: next, count: all.count).first { Self.movesOnto(all[$0]) } ?? next
        choicesTop = next
        return [.showPanel]
    }
}

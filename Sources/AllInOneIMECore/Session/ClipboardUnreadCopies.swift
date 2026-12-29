struct ClipboardUnreadCopies {
    struct Step {
        var without: ClipboardHistoryItem?
        var atMost: Int
    }

    private(set) var steps: [Step] = []

    mutating func leave(atMost room: Int, without copied: ClipboardHistoryItem?) {
        guard steps.first?.atMost != 0 else { return }
        if room <= 0 {
            steps = [Step(atMost: 0)]
        } else if copied == nil, let last = steps.indices.last {
            steps[last].atMost = min(steps[last].atMost, room)
        } else {
            steps.append(Step(without: copied, atMost: room))
        }
    }

    func left(of read: [ClipboardHistoryItem]) -> [ClipboardHistoryItem] {
        steps.reduce(read) { items, step in
            Array(items.filter { item in step.without.map { !$0.hasSameContent(as: item) } ?? true }.prefix(step.atMost))
        }
    }
}

extension ClipboardHistoryItem {
    func hasSameContent(as other: ClipboardHistoryItem) -> Bool { image?.id == other.image?.id && text == other.text }
}

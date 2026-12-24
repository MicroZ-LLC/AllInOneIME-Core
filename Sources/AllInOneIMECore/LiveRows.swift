import Foundation

public struct LiveRows<Row> {
    public private(set) var rows: [Row] = []
    public private(set) var query: String?
    public private(set) var highlight = 0
    private var top = 0
    public private(set) var highlightMoved = false
    private var recent: [(query: String, rows: [Row])] = []
    public let limit: Int
    public let shown: Int
    private let id: (Row) -> String

    public init(limit: Int, shown: Int = .max, id: @escaping (Row) -> String) {
        self.limit = limit
        self.shown = shown
        self.id = id
    }

    public mutating func show(_ query: String, instant: [Row] = [], fits: (Row) -> Bool) {
        guard query != self.query else { return }
        let listed = rows
        self.query = query
        highlightMoved = false
        if let known = recent.last(where: { $0.query == query }) {
            list(known.rows)
            return
        }
        var seen = Set(instant.map(id))
        list(instant + listed.filter { fits($0) && seen.insert(id($0)).inserted })
    }

    @discardableResult
    public mutating func receive(_ answer: [Row], for query: String, current: String?, isFinal: Bool = true,
                                 fits: (Row) -> Bool) -> Bool {
        guard isFinal || !answer.isEmpty else { return false }
        if isFinal { remember(answer, for: query) }
        guard let current else { return false }
        if query == current {
            self.query = query
            list(answer)
            return true
        }
        let listed = Set(rows.map(id))
        let added = answer.filter { fits($0) && !listed.contains(id($0)) }.prefix(max(shown - rows.count, 0))
        guard !added.isEmpty else { return false }
        rows += added
        return true
    }

    public mutating func list(_ new: [Row]) {
        let picked = highlightMoved && rows.indices.contains(highlight) ? id(rows[highlight]) : nil
        let new = Array(new.prefix(shown))
        rows = new
        if let picked, let index = new.firstIndex(where: { id($0) == picked }) {
            highlight = index
            top = firstShown
        } else {
            resetHighlight()
        }
    }

    public mutating func move(by step: Int, allowed: (Row) -> Bool = { _ in true }) {
        guard rows.contains(where: allowed) else { return }
        var index = highlight
        repeat { index = (index + step + rows.count) % rows.count } while !allowed(rows[index])
        highlight = index
        highlightMoved = true
        top = firstShown
    }

    public mutating func highlight(_ index: Int, moved: Bool = false) {
        guard rows.indices.contains(index) else { return }
        highlight = index
        highlightMoved = moved
        top = firstShown
    }

    public mutating func resetHighlight() {
        highlight = 0
        highlightMoved = false
        top = 0
    }

    public var firstShown: Int { ListPage.first(top: top, chosen: highlight, count: rows.count) }

    @discardableResult
    public mutating func turnPage(by step: Int, allowed: (Row) -> Bool = { _ in true }) -> Bool {
        guard let next = ListPage.turned(step, first: firstShown, count: rows.count) else { return false }
        top = next
        highlight = ListPage.window(first: next, count: rows.count).first { allowed(rows[$0]) } ?? next
        highlightMoved = true
        return true
    }

    public mutating func clear(everything: Bool = false) {
        rows = []
        query = nil
        resetHighlight()
        if everything { recent = [] }
    }

    public func knows(_ query: String) -> Bool { recent.contains { $0.query == query } }

    private mutating func remember(_ answer: [Row], for query: String) {
        recent.removeAll { $0.query == query }
        recent.append((query, answer))
        if recent.count > limit { recent.removeFirst(recent.count - limit) }
    }
}

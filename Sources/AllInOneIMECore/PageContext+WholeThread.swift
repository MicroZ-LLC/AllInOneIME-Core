import Foundation

extension PageContext {
    static let headerAtMost = 100
    static let wholeBlockRoles: Set = [
        "AXGroup", "AXParagraph", "AXHeading", "AXList", "AXListItem", "AXRow", "AXCell",
        "AXTable", "AXArticle", "AXBlockquote",
    ]

    static func isPinned(_ node: PageNode) -> Bool { node.frame.map { $0.height <= 1 } ?? false }

    static func takesWhole(_ scope: Scope, viewport: CGRect?) -> Bool {
        guard scope.thread, scope.main == nil, scope.node.role != "AXWebArea",
            !dialogSubroles.contains(scope.node.subrole ?? "")
        else { return false }
        var away = false
        func walk(_ node: PageNode) -> Bool {
            if node.focused && node.isField { return true }
            if !onScreen(node, viewport) { away = true }
            return node.children.contains(where: walk)
        }
        _ = walk(scope.node)
        return away
    }

    static func wholeRead(_ whole: PageNode, as scope: Scope) -> (way: [Int], read: (lines: [String], box: Range<Int>?), start: Int?)? {
        guard whole.role == scope.node.role, let way = indexPath(to: { $0.focused && $0.isField }, in: whole),
            way.count == scope.way.count
        else { return nil }
        let read = reading(whole, viewport: nil, limit: .max, field: way, buttons: false)
        return (way, read, messageStart(in: whole, way: way, read: read))
    }

    static func messageStart(in whole: PageNode, way: [Int], read: (lines: [String], box: Range<Int>?)) -> Int? {
        guard let box = read.box else { return nil }
        var nodes = [whole]
        for index in way { nodes.append(nodes[nodes.count - 1].children[index]) }
        var before = 0
        for level in stride(from: nodes.count - 2, through: 0, by: -1) {
            let beside = nodes[level].children[..<way[level]]
            let own = beside.reduce(0) { $0 + besideCount($1, nil) }
            before += own
            guard before >= threadBefore, own > 0 else { continue }
            guard let index = latest(in: nodes[level], before: way[level], count: { besideCount($0, nil) }) else { return nil }
            let others = beside.indices.filter { $0 != index }.map { beside[$0] }.filter { !isPane($0, nil) }
            guard let message = latestOnly(nodes[level].children[index], runs: labelsOnly(others, nil)) else { return nil }
            var trimmed = nodes[level], first = index, header = 0
            let undivided = message == trimmed.children[index]
            trimmed.children[index] = message
            while undivided, first > 0, header + visibleCount(trimmed.children[first - 1], nil) <= headerAtMost {
                header += visibleCount(trimmed.children[first - 1], nil)
                first -= 1
            }
            trimmed.children.removeFirst(first)
            let inner = reading(
                trimmed, viewport: nil, limit: .max, field: [way[level] - first] + way[(level + 1)...],
                buttons: false)
            return inner.box.map { max(0, box.lowerBound - $0.lowerBound) }
        }
        return nil
    }

    static func latest(in node: PageNode, before: Int? = nil, count: (PageNode) -> Int) -> Int? {
        let counts = node.children.prefix(before ?? node.children.count).map(count)
        guard let index = counts.lastIndex(where: { $0 >= threadBefore }),
            counts[(index + 1)...].reduce(0, +) <= labelsAtMost
        else { return nil }
        return index
    }

    static func latestOnly(_ node: PageNode, runs: Bool = false) -> PageNode? {
        let counts = node.children.map { visibleCount($0, nil) }.filter { $0 > 0 }
        let list =
            listRoles.contains(node.role)
            || (runs && counts.count >= listItemsAtLeast && counts.filter { $0 < threadBefore }.count * 2 > counts.count)
        guard list || counts.count == 1 else { return node }
        guard let index = latest(in: node, count: { visibleCount($0, nil) }) else { return list ? nil : node }
        guard let message = latestOnly(node.children[index], runs: runs && !list) else { return nil }
        var node = node
        node.children[index] = message
        node.children.removeFirst(index)
        return node
    }

    static func textBefore(_ read: (lines: [String], box: Range<Int>?)) -> Int {
        read.lines[..<(read.box?.lowerBound ?? read.lines.count)].reduce(0) { $0 + $1.count }
    }

    static func headAndEnd(
        _ lines: [String], box: Range<Int>, limit: Int, start: Int?,
        near: (lines: [String], box: Range<Int>)
    ) -> (lines: [String], box: Range<Int>)? {
        guard let start, start < box.lowerBound else { return nil }
        let message = box.lowerBound - start
        if near.box.lowerBound > message || (near.box.lowerBound == message && near.lines.first == lines[start]) { return nil }
        let own = Array(lines[box]), ownCount = own.joined(separator: "\n").count
        let room = limit - ownCount - (own.isEmpty ? 0 : 1) - 2
        guard room > 2 else { return nil }
        var head: [String] = [], used = 0, whole = 0
        for line in lines[start..<box.lowerBound] {
            let left = room / 2 - used - (head.isEmpty ? 0 : 1)
            guard line.count <= left else {
                if head.isEmpty, left > 0 { head = [clip(line, left)]; used = head[0].count }
                break
            }
            head.append(line)
            used += line.count + (head.count > 1 ? 1 : 0)
            whole += 1
        }
        var end: [String] = []
        for line in lines[(start + whole)..<box.lowerBound].reversed() {
            let left = room - used - 1 - end.reduce(0) { $0 + $1.count + 1 }
            guard line.count <= left else {
                if end.isEmpty, left > 0 { end = [String(line.suffix(left))] }
                break
            }
            end.insert(line, at: 0)
        }
        let kept = head + ["…"] + end
        return (kept + own, kept.count..<kept.count + own.count)
    }
}

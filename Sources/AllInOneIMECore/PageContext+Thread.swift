import Foundation

extension PageContext {
    static let threadBefore = 200
    static let threadGrowth = 1.25
    static let labelsAtMost = 40
    static let headingsAtMost = 150
    static let paneSubroles: Set = [
        "AXLandmarkNavigation", "AXLandmarkBanner", "AXLandmarkSearch", "AXLandmarkComplementary",
        "AXLandmarkContentInfo", "AXLandmarkMain", "AXTabPanel", "AXApplicationDialog",
        "AXApplicationAlertDialog",
    ]
    static let dialogSubroles: Set = ["AXApplicationDialog", "AXApplicationAlertDialog"]
    static let tableRoles: Set = ["AXTable", "AXGrid"]

    struct Scope {
        var node: PageNode
        var level: Int
        var way: [Int]
        var thread: Bool
        var main: PageNode?
    }

    static func threadScope(in page: PageNode, viewport: CGRect?) -> PageNode? { scope(in: page, viewport: viewport)?.node }

    static func scope(in page: PageNode, viewport: CGRect?) -> Scope? { climb(in: page, viewport: viewport)?.scope() }

    static func climb(in page: PageNode, viewport: CGRect?) -> Climb? {
        guard let way = indexPath(to: { $0.focused && $0.isField }, in: page) else { return nil }
        var nodes = [page]
        for index in way { nodes.append(nodes[nodes.count - 1].children[index]) }
        guard let box = nodes.last, box.role == "AXTextArea", !box.isPassword, box.subrole != "AXSearchField",
            !nodes.contains(where: { $0.subrole == "AXLandmarkSearch" })
        else { return nil }
        return Climb(nodes: nodes, way: way, viewport: viewport)
    }

    struct Climb {
        let nodes: [PageNode]
        let way: [Int]
        let viewport: CGRect?
        let form: Int

        init(nodes: [PageNode], way: [Int], viewport: CGRect?) {
            (self.nodes, self.way, self.viewport) = (nodes, way, viewport)
            form = Self.ownForm(nodes, way, viewport)
        }

        static func ownForm(_ nodes: [PageNode], _ way: [Int], _ viewport: CGRect?) -> Int {
            let levels = nodes.indices.dropLast()
            if let form = levels.first(where: { nodes[$0].subrole == "AXLandmarkForm" }) { return form }
            let region = levels.last { level in
                nodes[level].subrole == "AXLandmarkRegion"
                    && !(level..<nodes.count - 1).contains { inner in
                        nodes[inner].children.indices.contains { index in
                            let child = nodes[inner].children[index]
                            return index != way[inner] && (isListPane(child, viewport) || isTable(child))
                        }
                    }
            }
            return region ?? nodes.count
        }

        func scope() -> Scope? {
            if let dialog = dialog() { return scope(dialog, thread: textBefore(from: dialog) >= threadBefore) }
            var before = 0, shown = (headings: 0, labels: 0), visible = 0, found: (level: Int, visible: Int)?
            var above = -1
            for level in stride(from: nodes.count - 2, through: 0, by: -1) {
                let node = nodes[level], at = way[level]
                let list = found == nil ? composerThread(in: node, way: way[level...], viewport) : nil
                let others = node.children.indices.filter { $0 != at && $0 != list }.map { node.children[$0] }
                let beside = others.contains { isBoundary($0, level) }, web = isFrame(level)
                let counts = counts(level, list: list)
                let own = counts[..<at].reduce(0, +)
                visible += counts.reduce(0, +)
                if let thread = found {
                    guard !web, !beside, !others.contains(where: { isListPane($0, viewport) }) else { break }
                    guard
                        Double(visible) <= Double(thread.visible) * threadGrowth || labelsOnly(others, viewport)
                            || (level == above && earlierMessages(level, counts: counts))
                    else { break }
                    found = (level, thread.visible)
                    continue
                }
                let below = before
                before += own
                if beside { return boundary(level, own: own, below: below) }
                if web { return level > 0 ? scope(level, thread: before >= threadBefore) : nil }
                guard level < form else { continue }
                if before >= threadBefore, own > 0 { (found, above) = ((level, visible), level - 1); continue }
                if isLoose(shown), listBeside(level) { return scope(level + 1, thread: false) }
                let labels = labelCounts(node.children[..<at].filter { !isPane($0, viewport) }, viewport)
                shown = (shown.headings + labels.headings, shown.labels + labels.labels)
            }
            return found.map { scope($0.level, thread: true) }
        }

        func scope(_ level: Int, thread: Bool, main: PageNode? = nil) -> Scope {
            Scope(node: nodes[level], level: level, way: Array(way[level...]), thread: thread, main: main)
        }

        func dialog() -> Int? {
            for level in stride(from: nodes.count - 2, through: 0, by: -1) {
                if dialogSubroles.contains(nodes[level].subrole ?? "") { return level }
                if isFrame(level) { return nil }
            }
            return nil
        }

        func textBefore(from level: Int) -> Int {
            (level..<nodes.count - 1).reduce(0) { total, inner in
                let list = composerThread(in: nodes[inner], way: way[inner...], viewport)
                return total + counts(inner, list: list)[..<way[inner]].reduce(0, +)
            }
        }

        func counts(_ level: Int, list: Int?) -> [Int] {
            nodes[level].children.indices.map { index in
                let child = nodes[level].children[index]
                if index == way[level] { return 0 }
                return index == list ? visibleCount(child, viewport) : besideCount(child, viewport)
            }
        }

        func isFrame(_ level: Int) -> Bool {
            guard nodes[level].role == "AXWebArea" else { return false }
            guard level > 0, let frame = nodes[level].frame else { return true }
            return frame.height > 1 && frame.width > 1
        }

        func isBoundary(_ node: PageNode, _ level: Int) -> Bool {
            isLandmarkPane(node) || isTable(node) || (level < form && isNavigationList(node, viewport))
        }

        func boundary(_ level: Int, own: Int, below: Int) -> Scope {
            if own < threadBefore, let main = mainThread(level) { return scope(level + 1, thread: true, main: main) }
            return own >= threadBefore ? scope(level, thread: true) : scope(level + 1, thread: below >= threadBefore)
        }

        func earlierMessages(_ level: Int, counts: [Int]) -> Bool {
            let node = nodes[level], at = way[level], branch = nodes[level + 1]
            guard !counts[(at + 1)...].contains(where: { $0 > 0 }),
                let header = messageHeader(branch.children[..<way[level + 1]])
            else { return false }
            var expanded = false, labels = 0
            for index in 0..<at where counts[index] > 0 {
                let child = node.children[index]
                if child.role == branch.role {
                    if messageHeader(child.children[...]) == header { expanded = true; continue }
                    if messageRow(child) == header { continue }
                }
                labels += counts[index]
                if labels > labelsAtMost { return false }
            }
            return expanded
        }

        func messageHeader(_ children: ArraySlice<PageNode>) -> [String]? {
            let shown = children.filter { visibleCount($0, viewport) > 0 }
            guard shown.count > 1, let first = shown.first else { return nil }
            return messageRow(first)
        }

        func messageRow(_ node: PageNode) -> [String]? {
            let fields = node.children.filter { visibleCount($0, viewport) > 0 }
            guard fields.count > 1, !holdsHeading(node, viewport) else { return nil }
            let frames = fields.compactMap(\.frame)
            if let top = frames.map(\.minY).max(), let bottom = frames.map(\.maxY).min(), top >= bottom { return nil }
            return [node.role] + fields.map(\.role)
        }

        func listBeside(_ level: Int) -> Bool {
            nodes[level].children[..<way[level]].contains { !isPane($0, viewport) && isListPane($0, viewport) }
        }

        func isLoose(_ shown: (headings: Int, labels: Int)) -> Bool {
            shown.headings > 0 || shown.labels > labelsAtMost
        }

        func mainThread(_ level: Int) -> PageNode? {
            let node = nodes[level], at = way[level], branch = nodes[level + 1]
            guard visibleCount(branch, viewport) < threadBefore, !holdsHeading(branch, viewport) else { return nil }
            let mains = node.children.indices.filter { $0 != at }.flatMap { index in
                landmarks(in: node.children[index], "AXLandmarkMain", viewport).map { (index: index, node: $0) }
            }
            guard mains.count == 1, let main = mains.first, main.index < at,
                main.node.children.reduce(0, { $0 + (isPane($1, viewport) ? 0 : visibleCount($1, viewport, panes: false)) })
                    >= threadBefore
            else { return nil }
            return main.node
        }
    }

    static func threadText(_ scope: Scope, viewport: CGRect?, whole: PageNode? = nil) -> (text: String, box: Range<Int>, start: Int?)? {
        let shown = reading(scope.node, viewport: viewport, limit: .max, field: scope.way, buttons: false)
        let wholeRead = whole.flatMap { wholeRead($0, as: scope) }.flatMap { textBefore($0.read) >= textBefore(shown) ? $0 : nil }
        var read = wholeRead?.read ?? shown
        var start = wholeRead?.start
        if let main = scope.main {
            let lines = reading(main, viewport: viewport, limit: .max, field: [], panes: false, buttons: false).lines
            read = (lines + read.lines, read.box.map { $0.lowerBound + lines.count..<$0.upperBound + lines.count })
            start = start.map { $0 + lines.count }
        }
        let split = read.lines.map { $0.components(separatedBy: "\n") }
        func line(_ index: Int) -> Int { split[..<index].reduce(0) { $0 + $1.count } }
        let lines = split.flatMap { $0 }
        let box = read.box.map { line($0.lowerBound)..<line($0.upperBound) } ?? lines.count..<lines.count
        let first = start.map(line)
        let kept = nearBox(lines, box: box, limit: Limits.visible, start: first)
        let text = kept.lines.joined(separator: "\n")
        guard !text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else { return nil }
        return (text, kept.box, first.map { max(0, kept.box.lowerBound - (box.clamped(to: 0..<lines.count).lowerBound - $0)) })
    }

    static func nearBox(_ lines: [String], box: Range<Int>, limit: Int, start: Int? = nil) -> (lines: [String], box: Range<Int>) {
        let box = box.clamped(to: 0..<lines.count)
        let near = nearest(lines, box: box, limit: limit)
        return headAndEnd(lines, box: box, limit: limit, start: start, near: near) ?? near
    }

    private static func nearest(_ lines: [String], box: Range<Int>, limit: Int) -> (lines: [String], box: Range<Int>) {
        guard lines.joined(separator: "\n").count > limit else { return (lines, box) }
        var kept = Array(lines[box]), total = kept.joined(separator: "\n").count
        if total > limit {
            kept = [clip(kept.joined(separator: " "), limit)]
            total = kept[0].count
        }
        let own = kept.count
        var start = 0
        for line in lines[..<box.lowerBound].reversed() {
            let room = limit - total - (kept.isEmpty ? 0 : 1)
            guard line.count <= room else {
                if start == 0, room > 0 {
                    kept.insert(String(line.suffix(room)), at: 0)
                    (start, total) = (1, limit)
                }
                break
            }
            total += line.count + (kept.isEmpty ? 0 : 1)
            kept.insert(line, at: 0)
            start += 1
        }
        for line in lines[box.upperBound...] {
            guard total + line.count + (kept.isEmpty ? 0 : 1) <= limit else { break }
            total += line.count + (kept.isEmpty ? 0 : 1)
            kept.append(line)
        }
        return (kept, start..<start + own)
    }

    static func indexPath(to matches: (PageNode) -> Bool, in page: PageNode) -> [Int]? {
        if matches(page) { return [] }
        for (index, child) in page.children.enumerated() {
            if let below = indexPath(to: matches, in: child) { return [index] + below }
        }
        return nil
    }
}

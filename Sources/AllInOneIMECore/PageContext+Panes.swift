import Foundation

extension PageContext {
    static let listItemsAtLeast = 5
    static let listItemAtMost = 100
    static let listRoles: Set = ["AXList", "AXOutline"]
    static let itemRoles: Set = ["AXLink", "AXRow", "AXCell"]
    static let controlBarRoles: Set = ["AXToolbar", "AXTabGroup", "AXMenuBar"]

    static func isPane(_ node: PageNode, _ viewport: CGRect?) -> Bool {
        isLandmarkPane(node) || isTable(node) || isNavigationList(node, viewport)
    }

    static func isLandmarkPane(_ node: PageNode) -> Bool {
        if paneSubroles.contains(node.subrole ?? "") { return true }
        var panes = 0, rest: [PageNode] = []
        for child in node.children where shownCount(child, nil) > 0 {
            if isLandmarkPane(child) { panes += 1 } else { rest.append(child) }
        }
        return panes > 0 && labelsOnly(rest, nil)
    }

    static func isTable(_ node: PageNode) -> Bool {
        isOrOnlyWraps(node, nil) { tableRoles.contains($0.role) }
    }

    static func isListPane(_ node: PageNode, _ viewport: CGRect?) -> Bool {
        guard visibleCount(node, viewport) > 0 else { return false }
        return isOrOnlyWraps(node, viewport) { listRoles.contains($0.role) } || holdsItems(node, viewport)
    }

    static func isNavigationList(_ node: PageNode, _ viewport: CGRect?) -> Bool {
        isListPane(node, viewport) && isNavigation(node, viewport)
    }

    static func holdsItems(_ node: PageNode, _ viewport: CGRect?) -> Bool {
        let total = visibleCount(node, viewport)
        func run(_ list: PageNode) -> Bool {
            guard onScreen(list, viewport) else { return false }
            let counts = list.children.map { visibleCount($0, viewport) }
            let items = list.children.indices.filter { counts[$0] > 0 }
            let item = { isItem(list.children[$0], viewport, itemRoles) || isNavigationItem(list.children[$0], viewport) }
            if items.count >= listItemsAtLeast, items.allSatisfy({ counts[$0] < listItemAtMost }),
                items.filter(item).count * 2 > items.count,
                items.reduce(0, { $0 + counts[$1] }) * 2 >= total
            {
                return true
            }
            return list.children.contains(where: run)
        }
        return total > 0 && run(node)
    }

    static func isNavigation(_ node: PageNode, _ viewport: CGRect?) -> Bool {
        let total = visibleCount(node, viewport)
        func list(_ candidate: PageNode) -> Bool {
            let text = visibleCount(candidate, viewport)
            guard text > 0, total - text <= labelsAtMost else { return false }
            if candidate.role == "AXOutline" { return true }
            let items = candidate.children.filter { visibleCount($0, viewport) > 0 }
            if items.count >= 2, items.filter({ isNavigationItem($0, viewport) }).count * 2 > items.count { return true }
            return candidate.children.contains(where: list)
        }
        return list(node)
    }

    static func isNavigationItem(_ node: PageNode, _ viewport: CGRect?) -> Bool {
        let text = visibleCount(node, viewport), links = linkCount(node, viewport)
        return links * 2 > text && text - links <= labelsAtMost
    }

    static func composerThread(in node: PageNode, way: ArraySlice<Int>, _ viewport: CGRect?) -> Int? {
        guard let at = way.first, (1...2).contains(way.count),
            let index = node.children[..<at].lastIndex(where: { visibleCount($0, viewport) > 0 })
        else { return nil }
        let list = node.children[index]
        guard visibleCount(list, viewport) >= threadBefore, !isLandmarkPane(list), !isTable(list),
            isNavigationList(list, viewport), !listItems(list, viewport).allSatisfy({ isBareLink($0, viewport) })
        else { return nil }
        return index
    }

    static func listItems(_ node: PageNode, _ viewport: CGRect?) -> [PageNode] {
        let shown = node.children.filter { shownCount($0, viewport) > 0 }
        if listRoles.contains(node.role) { return shown }
        let items = shown.filter { child in
            let counts = labelCounts([child], viewport)
            return counts.labels > 0 || counts.headings == 0
        }
        return items.count == 1 ? listItems(items[0], viewport) : items
    }

    static func isBareLink(_ node: PageNode, _ viewport: CGRect?) -> Bool {
        linkCount(node, viewport) == visibleCount(node, viewport)
    }

    static func isItem(_ node: PageNode, _ viewport: CGRect?, _ roles: Set<String>) -> Bool {
        guard onScreen(node, viewport) else { return false }
        if roles.contains(node.role) { return true }
        let shown = node.children.filter { visibleCount($0, viewport) > 0 }
        return shown.count == 1 && isItem(shown[0], viewport, roles)
    }

    static func isOrOnlyWraps(_ node: PageNode, _ viewport: CGRect?, _ matches: (PageNode) -> Bool) -> Bool {
        guard onScreen(node, viewport) else { return false }
        if matches(node) { return true }
        let shown = node.children.filter { visibleCount($0, viewport) > 0 }
        return shown.count == 1 && isOrOnlyWraps(shown[0], viewport, matches)
    }

    static func landmarks(in node: PageNode, _ subrole: String, _ viewport: CGRect?) -> [PageNode] {
        guard onScreen(node, viewport) else { return [] }
        return node.subrole == subrole ? [node] : node.children.flatMap { landmarks(in: $0, subrole, viewport) }
    }

    static func holdsHeading(_ node: PageNode, _ viewport: CGRect?) -> Bool {
        guard onScreen(node, viewport) else { return false }
        return node.role == "AXHeading" || node.children.contains { holdsHeading($0, viewport) }
    }

    static func besideCount(_ node: PageNode, _ viewport: CGRect?) -> Int {
        isPane(node, viewport) ? 0 : visibleCount(node, viewport)
    }

    static func visibleCount(_ node: PageNode, _ viewport: CGRect?, panes: Bool = true) -> Int {
        guard onScreen(node, viewport), !node.isControl, !controlBarRoles.contains(node.role),
            panes || !(paneSubroles.contains(node.subrole ?? "") || tableRoles.contains(node.role))
        else { return 0 }
        if node.role == "AXStaticText", let count = node.value?.trimmingCharacters(in: .whitespacesAndNewlines).count, count > 0 {
            return count
        }
        return node.children.reduce(0) { $0 + visibleCount($1, viewport, panes: panes) }
    }

    static func linkCount(_ node: PageNode, _ viewport: CGRect?) -> Int {
        node.role == "AXLink" ? visibleCount(node, viewport) : node.children.reduce(0) { $0 + linkCount($1, viewport) }
    }

    static func shownCount(_ node: PageNode, _ viewport: CGRect?) -> Int {
        guard onScreen(node, viewport) else { return 0 }
        if node.isControl { return node.label?.count ?? 0 }
        if node.role == "AXStaticText", let count = node.value?.trimmingCharacters(in: .whitespacesAndNewlines).count, count > 0 {
            return count
        }
        return node.children.reduce(0) { $0 + shownCount($1, viewport) }
    }

    static func labelCounts(_ nodes: some Sequence<PageNode>, _ viewport: CGRect?) -> (headings: Int, labels: Int) {
        var headings = 0, labels = 0
        func count(_ node: PageNode, heading: Bool) {
            guard onScreen(node, viewport), !node.isControl, !controlBarRoles.contains(node.role) else { return }
            if node.role == "AXStaticText", let count = node.value?.trimmingCharacters(in: .whitespacesAndNewlines).count {
                if heading { headings += count } else { labels += count }
                return
            }
            node.children.forEach { count($0, heading: heading || node.role == "AXHeading") }
        }
        nodes.forEach { count($0, heading: false) }
        return (headings, labels)
    }

    static func labelsOnly(_ nodes: [PageNode], _ viewport: CGRect?) -> Bool {
        let counts = labelCounts(nodes, viewport)
        return counts.labels <= labelsAtMost && counts.headings + counts.labels <= headingsAtMost
    }

    static func onScreen(_ node: PageNode, _ viewport: CGRect?) -> Bool {
        guard let viewport, let frame = node.frame else { return true }
        return frame.height > 1 && frame.intersects(viewport)
    }
}

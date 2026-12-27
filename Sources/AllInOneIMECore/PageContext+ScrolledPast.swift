import Foundation

extension PageContext {
    static func scopeReadWhole(
        in page: PageNode, viewport: CGRect?,
        readWhole: (_ hops: Int) -> PageNode?
    ) -> (scope: Scope, whole: PageNode?)? {
        guard let climb = climb(in: page, viewport: viewport), let inView = climb.scope() else { return nil }
        if inView.thread {
            return (inView, takesWhole(inView, viewport: viewport) ? readWhole(inView.way.count) : nil)
        }
        guard let level = climb.levelScrolledPast() else { return (inView, nil) }
        let scrolledPast = climb.scope(level, thread: true)
        guard let whole = readWhole(scrolledPast.way.count), isThread(whole, as: scrolledPast, viewport: viewport) else {
            return (inView, nil)
        }
        return (scrolledPast, whole)
    }

    static func isThread(_ whole: PageNode, as scope: Scope, viewport: CGRect?) -> Bool {
        guard whole.role == scope.node.role, let climb = climb(in: whole, viewport: nil), climb.way.count == scope.way.count,
            let read = climb.scope(), read.thread, read.main == nil, read.level == 0
        else { return false }
        return !climb.isLoose(below: 0)
            && climb.nodes[0].children[..<climb.way[0]].allSatisfy {
                onScreen($0, viewport) || besideCount($0, nil) == 0 || climb.isAboveBox($0)
            }
    }

    static func isUnread(_ node: PageNode) -> Bool { node.role.isEmpty }

    static func holdsUnread(_ node: PageNode) -> Bool { isUnread(node) || node.children.contains(where: holdsUnread) }

    static func isKnownPane(_ node: PageNode) -> Bool {
        isLandmarkPane(node) || tableRoles.contains(node.role) || (!holdsUnread(node) && isPane(node, nil))
    }
}

extension PageContext.Climb {
    func levelScrolledPast() -> Int? {
        guard dialog() == nil else { return nil }
        for level in stride(from: nodes.count - 2, through: 0, by: -1) {
            if nodes[level].role == "AXWebArea" { return nil }
            guard level < form else { continue }
            let children = nodes[level].children
            if children[..<way[level]].contains(where: { !PageContext.isKnownPane($0) && holdsTextScrolledOff($0) }) {
                return isLoose(below: level) ? nil : level
            }
            if children.indices.contains(where: { $0 != way[level] && isBoundary(children[$0], level) }) { return nil }
        }
        return nil
    }

    func holdsTextScrolledOff(_ node: PageNode) -> Bool {
        if PageContext.onScreen(node, viewport) { return node.children.contains(where: holdsTextScrolledOff) }
        return isAboveBox(node) && (PageContext.isUnread(node) || PageContext.visibleCount(node, nil) > 0)
    }

    func isAboveBox(_ node: PageNode) -> Bool {
        guard let frame = node.frame, let box = nodes.last?.frame else { return false }
        return frame.minY <= box.minY && frame.minX < box.maxX && box.minX < frame.maxX
    }

    func isLoose(below level: Int) -> Bool {
        let beside = (level + 1..<max(level + 1, min(form, nodes.count - 1))).flatMap { inner in
            nodes[inner].children[..<way[inner]].filter { !PageContext.isPane($0, viewport) }
        }
        return isLoose(PageContext.labelCounts(beside, viewport))
    }
}

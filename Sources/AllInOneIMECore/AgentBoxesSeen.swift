import Foundation

public struct AgentBoxesSeen<Box: Equatable & Sendable>: Sendable {
    private struct Seen: Sendable {
        let box: Box
        let app: String
        let label: String?
        let pane: AgentPane
        let since: TimeInterval
        var inThisLook = true

        func isSame(as field: AgentField, in box: Box) -> Bool {
            self.box == box && app == field.app && label == field.place?.label && pane == field.pane
        }
    }

    private let settling: TimeInterval
    private var seen: [Seen] = []

    public init(settling: TimeInterval = 0.9) { self.settling = settling }

    public mutating func startLook() {
        seen = seen.filter(\.inThisLook)
        for index in seen.indices { seen[index].inThisLook = false }
    }

    public mutating func wasTypedIn(_ box: Box, at place: AgentPlace) {
        seen.removeAll { $0.box == box }
        seen.append(Seen(box: box, app: place.app, label: place.place.label, pane: place.pane, since: -.infinity))
    }

    public mutating func hasJustOpened(_ box: Box, as field: AgentField, at uptime: TimeInterval) -> Bool {
        let since = seen.first { $0.isSame(as: field, in: box) }?.since ?? uptime
        seen.removeAll { $0.box == box }
        seen.append(Seen(box: box, app: field.app, label: field.place?.label, pane: field.pane, since: since))
        return uptime - since < settling
    }
}

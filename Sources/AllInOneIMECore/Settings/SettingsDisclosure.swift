public struct SettingsDisclosure: Equatable, Sendable {
    public private(set) var clicked: Bool?

    public init() {}

    public func isExpanded(opensByItself: Bool) -> Bool { clicked ?? opensByItself }

    public mutating func click(_ expanded: Bool) { clicked = expanded }

    public mutating func reset() { clicked = nil }
}

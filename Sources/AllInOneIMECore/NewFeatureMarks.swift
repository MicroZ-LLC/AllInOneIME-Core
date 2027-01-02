import Foundation

public enum NewFeature: String, CaseIterable, Sendable {
    case translateAsYouType
}

public struct NewFeatureMarks: Equatable, Sendable {
    public static let mostAtOnce = 3
    public static let lifetime: TimeInterval = 14 * 24 * 60 * 60

    public private(set) var began: [String: Date]

    public init(began: [String: Date] = [:]) { self.began = began }

    public mutating func start(_ features: [String], freshInstall: Bool, at now: Date) {
        let unknown = features.filter { began[$0] == nil }
        for (index, feature) in unknown.enumerated() {
            began[feature] = freshInstall || index >= Self.mostAtOnce ? .distantPast : now
        }
    }

    public mutating func settle(_ feature: String) { began[feature] = .distantPast }

    public func marked(at now: Date) -> Set<String> {
        Set(began.filter { now.timeIntervalSince($0.value) < Self.lifetime }.keys)
    }
}

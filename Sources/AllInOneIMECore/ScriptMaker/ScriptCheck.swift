public struct ScriptCheck: Codable, Equatable, Sendable {
    public static let most = 12
    public static let longestTogether = 500

    public var typed: String
    public var wanted: String

    public init(typed: String, wanted: String) {
        self.typed = typed
        self.wanted = wanted
    }

    public func holds(_ result: String) -> Bool { ScriptMaking.same(result, wanted) }

    var trimmed: ScriptCheck { ScriptCheck(typed: ScriptIdea.trimmed(typed), wanted: ScriptIdea.trimmed(wanted)) }

    static func problem(_ checks: [ScriptCheck]) -> ScriptIdea.Problem? {
        if checks.contains(where: { $0.typed.isEmpty || $0.wanted.isEmpty }) { return .empty }
        let length = checks.map { $0.typed.utf16.count + $0.wanted.utf16.count }.reduce(0, +)
        return checks.count > most || length > longestTogether ? .tooManyChecks : nil
    }
}

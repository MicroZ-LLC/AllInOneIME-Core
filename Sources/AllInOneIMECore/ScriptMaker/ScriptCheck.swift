public struct ScriptCheck: Codable, Equatable, Sendable {
    public static let most = 12
    public static let longestTogether = 400

    public var typed: String
    public var wanted: String
    public var refuses: Bool?

    public init(typed: String, wanted: String) {
        self.typed = typed
        self.wanted = wanted
    }

    public static func refusal(of typed: String) -> ScriptCheck {
        var check = ScriptCheck(typed: typed, wanted: "")
        check.refuses = true
        return check
    }

    public var isRefusal: Bool { refuses == true }

    public func holds(_ result: String) -> Bool { !isRefusal && ScriptMaking.same(result, wanted) }

    var trimmed: ScriptCheck {
        var check = self
        (check.typed, check.wanted) = (ScriptIdea.trimmed(typed), ScriptIdea.trimmed(wanted))
        return check
    }

    static func problem(_ checks: [ScriptCheck]) -> ScriptIdea.Problem? {
        if checks.contains(where: { $0.typed.isEmpty || ($0.wanted.isEmpty && !$0.isRefusal) }) { return .empty }
        let length = checks.map { $0.typed.utf16.count + $0.wanted.utf16.count }.reduce(0, +)
        return checks.count > most || length > longestTogether ? .tooManyChecks : nil
    }
}

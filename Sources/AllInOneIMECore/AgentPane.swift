import Foundation

public struct AgentPane: Equatable, Sendable {
    private let conversation: String?

    public static let unknown = AgentPane(conversation: nil)

    public static func chat(_ channel: String, in team: String) -> AgentPane {
        isID(channel, startingWith: channelLetters) ? within(team, channel) : .unknown
    }

    public static func thread(_ id: String, in team: String) -> AgentPane {
        let parts = id.split(separator: "-", omittingEmptySubsequences: false)
        guard parts.count == 2, isID(String(parts[0]), startingWith: channelLetters), isTimestamp(parts[1]) else { return .unknown }
        return within(team, id)
    }

    public static func box(_ id: UUID) -> AgentPane { AgentPane(conversation: id.uuidString) }

    private static func within(_ team: String, _ id: String) -> AgentPane {
        isID(team, startingWith: teamLetters) ? AgentPane(conversation: "\(team)/\(id)") : .unknown
    }

    private init(conversation: String?) { self.conversation = conversation }

    public struct Holder: Equatable, Sendable {
        public var id: String
        public var classes: [String]
        public var page: URL?

        public init(id: String = "", classes: [String] = [], page: URL? = nil) {
            self.id = id
            self.classes = classes
            self.page = page
        }
    }

    public static let holdersToRead = 24
    private static let chatBox = "p-workspace__input--message_pane"
    private static let threadBox = "p-threads_footer__input"
    private static let threadInput = "-thread-list-Thread_input"
    private static let teamLetters: Set<Character> = ["T", "E"]
    private static let channelLetters: Set<Character> = ["C", "D", "G"]

    public init(holders: [Holder]) {
        let classes = Set(holders.flatMap(\.classes))
        let thread = holders.map(\.id).first { $0.hasSuffix(Self.threadInput) }.map { String($0.dropLast(Self.threadInput.count)) }
        let page = holders.compactMap(\.page).first.flatMap(Self.teamAndChannel)
        switch (classes.contains(Self.chatBox), classes.contains(Self.threadBox), thread, page) {
        case let (true, false, nil, page?): self = .chat(page.channel, in: page.team)
        case let (false, true, thread?, page?): self = .thread(thread, in: page.team)
        default: self = .unknown
        }
    }

    private static func teamAndChannel(_ page: URL) -> (team: String, channel: String)? {
        let path = page.pathComponents
        guard page.scheme == "https", page.host == "app.slack.com", path.count >= 3, path[1] == "client" else { return nil }
        return (path[2], path.count > 3 ? path[3] : "")
    }

    private static func isID(_ text: String, startingWith letters: Set<Character>) -> Bool {
        text.count >= 6 && text.first.map(letters.contains) == true && text.allSatisfy { $0.isASCII && ($0.isUppercase || $0.isNumber) }
    }

    private static func isTimestamp(_ text: Substring) -> Bool {
        let parts = text.split(separator: ".", omittingEmptySubsequences: false)
        return parts.count == 2 && parts.allSatisfy { !$0.isEmpty && $0.allSatisfy { $0.isASCII && $0.isNumber } }
    }

    func isSame(as other: AgentPane) -> Bool { self == other && self != .unknown }

    public var link: URL? {
        guard let (team, id) = conversation.flatMap(Self.teamAndID) else { return nil }
        let parts = id.split(separator: "-").map(String.init)
        let thread = parts.dropFirst().map { URLQueryItem(name: "thread_ts", value: $0) }
        var link = URLComponents()
        (link.scheme, link.host) = ("slack", "channel")
        link.queryItems = [URLQueryItem(name: "team", value: team), URLQueryItem(name: "id", value: parts.first)] + thread
        return link.url
    }

    private static func teamAndID(_ conversation: String) -> (team: String, id: String)? {
        let parts = conversation.split(separator: "/", omittingEmptySubsequences: false).map(String.init)
        return parts.count == 2 ? (parts[0], parts[1]) : nil
    }
}

extension AgentPane: Codable {
    public init(from decoder: any Decoder) throws {
        guard let (team, id) = Self.teamAndID(try decoder.singleValueContainer().decode(String.self)) else {
            self = .unknown
            return
        }
        self = id.contains("-") ? .thread(id, in: team) : .chat(id, in: team)
    }

    public func encode(to encoder: any Encoder) throws {
        var container = encoder.singleValueContainer()
        try container.encode(conversation ?? "")
    }
}

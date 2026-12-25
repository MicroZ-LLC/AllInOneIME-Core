import Foundation

public enum AgentPane: Equatable, Sendable {
    case chat
    case thread(String)
    case unknown

    public struct Holder: Equatable, Sendable {
        public var id: String
        public var classes: [String]

        public init(id: String = "", classes: [String] = []) {
            self.id = id
            self.classes = classes
        }
    }

    public static let holdersToRead = 8
    static let chatBox = "p-workspace__input--message_pane"
    static let threadBox = "p-threads_footer__input"
    static let threadInput = "-thread-list-Thread_input"

    public init(holders: [Holder]) {
        let classes = Set(holders.flatMap(\.classes))
        let thread = holders.map(\.id).first { $0.hasSuffix(Self.threadInput) && $0.count > Self.threadInput.count }
        switch (classes.contains(Self.chatBox), classes.contains(Self.threadBox), thread) {
        case (true, false, nil): self = .chat
        case let (false, true, thread?): self = .thread(String(thread.dropLast(Self.threadInput.count)))
        default: self = .unknown
        }
    }
}

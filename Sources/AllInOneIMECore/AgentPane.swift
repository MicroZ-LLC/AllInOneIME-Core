import Foundation

public struct AgentPane: Equatable, Sendable {
    enum Kind: Equatable, Sendable { case chat, thread(String), unknown }

    let kind: Kind
    var workspace: String?

    public static let chat = AgentPane(kind: .chat)
    public static let unknown = AgentPane(kind: .unknown)
    public static func thread(_ id: String) -> AgentPane { AgentPane(kind: .thread(id)) }

    private init(kind: Kind) { self.kind = kind }

    public struct Holder: Equatable, Sendable {
        public var id: String
        public var classes: [String]
        public var label: String?

        public init(id: String = "", classes: [String] = [], label: String? = nil) {
            self.id = id
            self.classes = classes
            self.label = label
        }

        public var isWorkspace: Bool { classes.contains(AgentPane.workspaceHolder) }
    }

    public static let holdersToRead = 16
    static let chatBox = "p-workspace__input--message_pane"
    static let threadBox = "p-threads_footer__input"
    static let threadInput = "-thread-list-Thread_input"
    static let workspaceHolder = "p-client_workspace_wrapper"

    public init(holders: [Holder]) {
        let classes = Set(holders.flatMap(\.classes))
        let thread = holders.map(\.id).first { $0.hasSuffix(Self.threadInput) && $0.count > Self.threadInput.count }
        switch (classes.contains(Self.chatBox), classes.contains(Self.threadBox), thread) {
        case (true, false, nil): kind = .chat
        case let (false, true, thread?): kind = .thread(String(thread.dropLast(Self.threadInput.count)))
        default: kind = .unknown
        }
        workspace = holders.first(where: \.isWorkspace)?.label.flatMap { $0.isEmpty ? nil : $0 }
    }

    func isSame(as other: AgentPane) -> Bool { kind == other.kind && kind != .unknown }

    func chat(in window: String) -> String? {
        guard let workspace, let end = window.range(of: " - \(workspace) - ", options: .backwards) else { return nil }
        return String(window[..<end.lowerBound])
    }
}

import Foundation

public struct AgentPane: Equatable, Sendable {
    enum Kind: Equatable, Sendable { case chat, thread(String), unknown }

    let kind: Kind
    let workspace: String

    public static let unknown = AgentPane(kind: .unknown, workspace: "")
    public static func chat(in workspace: String) -> AgentPane { AgentPane(kind: .chat, workspace: workspace) }
    public static func thread(_ id: String, in workspace: String) -> AgentPane { AgentPane(kind: .thread(id), workspace: workspace) }

    private init(kind: Kind, workspace: String) {
        self.kind = Self.isBlank(workspace) ? .unknown : kind
        self.workspace = self.kind == .unknown ? "" : workspace
    }

    private static func isBlank(_ name: String) -> Bool {
        name.unicodeScalars.allSatisfy { $0.properties.isWhitespace || $0.properties.isDefaultIgnorableCodePoint }
    }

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
        let workspace = holders.first(where: \.isWorkspace)?.label ?? ""
        switch (classes.contains(Self.chatBox), classes.contains(Self.threadBox), thread) {
        case (true, false, nil): self = .chat(in: workspace)
        case let (false, true, thread?): self = .thread(String(thread.dropLast(Self.threadInput.count)), in: workspace)
        default: self = .unknown
        }
    }

    func isSame(as other: AgentPane) -> Bool { self == other && kind != .unknown }

    func chat(in window: String) -> String {
        window.range(of: " - \(workspace) - ", options: .backwards).map { String(window[..<$0.lowerBound]) } ?? window
    }
}

import AllInOneIMECore

public struct PanelAction: Equatable, Sendable {
    public var name: String
    public var item: String?
    public var value: AIConfig.JSONValue?

    public init(_ name: String, item: String? = nil, value: AIConfig.JSONValue? = nil) {
        self.name = name
        self.item = item
        self.value = value
    }
}

public struct PanelAnswer: Codable, Equatable, Sendable {
    public var document: AIConfig.JSONValue
    public var message: String?

    public init(document: AIConfig.JSONValue, message: String? = nil) {
        self.document = document
        self.message = message
    }
}

public struct PanelReply: Equatable, Sendable {
    public var document: AIConfig.JSONValue?
    public var message: String?

    public init(document: AIConfig.JSONValue? = nil, message: String? = nil) {
        (self.document, self.message) = (document, message)
    }
}

public protocol WirePanel: AnyObject, Sendable {
    func document() -> AIConfig.JSONValue
    func perform(_ action: PanelAction) async -> PanelReply
}

extension WireServer {
    func panelAnswer(_ action: PanelAction?, re: UInt32, on connection: Connection) -> [EngineMessage] {
        guard connection.settings, let panel else {
            let asked = connection.capabilities.contains(Hello.settings)
            return [.error(re: re, code: asked ? .notAllowed : .unknownType, message: "no panel for this client")]
        }
        guard let action else { return [.panel(re: re, PanelAnswer(document: panel.document()))] }
        guard action.name.utf16.count <= FieldLimits.app else {
            return [.error(re: re, code: .badMessage, message: "action over its limit")]
        }
        environment.log("connection \(connection.id): panelAction \(action.name.prefix(16))")
        Task {
            let reply = await panel.perform(action)
            push(.panel(re: re, PanelAnswer(document: reply.document ?? panel.document(), message: reply.message)), to: connection)
        }
        return []
    }

    public func panelChanged() {
        for connection in openConnections where connection.settings { push(.panelChanged, to: connection) }
    }

    func push(_ message: EngineMessage, to connection: Connection) {
        connection.queue.async {
            guard connection.isOpen, let data = self.encode(connection.frame(message)) else { return }
            self.push(connection.id, data)
        }
    }
}

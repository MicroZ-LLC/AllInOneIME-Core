import Foundation

public final class MCPServerSettings: Sendable {
    public enum Listing: Equatable, Sendable {
        case listing
        case listed(readOnly: Int, total: Int)
        case failed(MCPToolListError)
        case notSaved(String)
    }

    private struct State {
        var servers: [SessionAgent: [MCPServer]] = [:]
        var reading: Set<SessionAgent> = []
        var read: [SessionAgent: Date] = [:]
        var listings: [String: Listing] = [:]
        var turns: [String: Int] = [:]
        var changed: @Sendable () -> Void = {}
        var keep: Keep = { _, _, _, _ in nil }
        var isChecked: IsChecked = { _, _ in false }
    }

    typealias IsChecked = @Sendable (SessionAgent, String) -> Bool
    typealias Keep = @Sendable (SessionAgent, String, [String], _ isLatest: () -> Bool) -> SettingsProblem?

    static let rereadAfter: TimeInterval = 10

    private let found: @Sendable (SessionAgent) -> [MCPServer]
    private let list: @Sendable (MCPServer) async throws -> [MCPTool]
    private let now: @Sendable () -> Date
    private let state = Locked(initialState: State())

    public init(
        found: @escaping @Sendable (SessionAgent) -> [MCPServer],
        list: @escaping @Sendable (MCPServer) async throws -> [MCPTool] = { try await MCPToolList.list($0) },
        now: @escaping @Sendable () -> Date = { Date() }
    ) {
        (self.found, self.list, self.now) = (found, list, now)
    }

    func attach(changed: @escaping @Sendable () -> Void, isChecked: @escaping IsChecked, keep: @escaping Keep) {
        state.withLock { ($0.changed, $0.isChecked, $0.keep) = (changed, isChecked, keep) }
    }

    func servers(_ agent: SessionAgent) -> [MCPServer]? {
        let (servers, looks) = state.withLock { state -> ([MCPServer]?, Bool) in
            let isOld = state.read[agent].map { abs(now().timeIntervalSince($0)) >= Self.rereadAfter } ?? true
            let looks = isOld && state.reading.insert(agent).inserted
            return (state.servers[agent], looks)
        }
        if looks { Task.detached { [self] in look(agent) } }
        return servers
    }

    private func look(_ agent: SessionAgent) {
        let servers = found(agent)
        let (before, changed) = state.withLock { state -> ([MCPServer]?, @Sendable () -> Void) in
            defer { (state.servers[agent], state.read[agent]) = (servers, now()) }
            state.reading.remove(agent)
            return (state.servers[agent], state.changed)
        }
        let redefined = (before ?? []).filter { !servers.contains($0) }.map(\.name)
        var turns = redefined.reduce(into: [String: Int]()) { $0[$1] = forgetTools(of: $1, agent) }
        for server in servers where before?.contains(where: { $0.name == server.name }) != true {
            turns[server.name] = turn(of: server.name, agent)
        }
        if before != servers { changed() }
        let isChecked = state.withLock { $0.isChecked }
        for server in servers {
            if let turn = turns[server.name], isChecked(agent, server.name) { listTools(of: server, agent, ifStill: turn) }
        }
    }

    private func forgetTools(of name: String, _ agent: SessionAgent) -> Int {
        let turn = drop(name, agent)
        _ = state.withLock { $0.keep }(agent, name, []) { isLatest(Self.key(name, agent), turn) }
        return turn
    }

    private func turn(of name: String, _ agent: SessionAgent) -> Int { state.withLock { $0.turns[Self.key(name, agent)] ?? 0 } }

    @discardableResult
    func drop(_ name: String, _ agent: SessionAgent) -> Int {
        let key = Self.key(name, agent)
        return state.withLock { state in
            let turn = (state.turns[key] ?? 0) + 1
            (state.turns[key], state.listings[key]) = (turn, nil)
            return turn
        }
    }

    func check(_ name: String, _ agent: SessionAgent) {
        guard let server = state.withLock({ $0.servers[agent]?.first { $0.name == name } }) else { return }
        listTools(of: server, agent)
    }

    private static func key(_ name: String, _ agent: SessionAgent) -> String { agent.rawValue + "/" + name }

    private func nextTurn(_ key: String, ifStill expected: Int?) -> Int? {
        state.withLock { state in
            let turn = state.turns[key] ?? 0
            guard expected == nil || expected == turn else { return nil }
            state.turns[key] = turn + 1
            return turn + 1
        }
    }

    private func listTools(of server: MCPServer, _ agent: SessionAgent, ifStill expected: Int? = nil) {
        let key = Self.key(server.name, agent)
        guard let turn = nextTurn(key, ifStill: expected) else { return }
        show(.listing, key, turn)
        Task.detached { [self] in
            guard isLatest(key, turn) else { return }
            do {
                let tools = try await list(server)
                let readOnly = tools.filter(\.readOnly).map(\.name)
                let problem = state.withLock { $0.keep }(agent, server.name, readOnly) { isLatest(key, turn) }
                let listed = Listing.listed(readOnly: readOnly.count, total: tools.count)
                show(problem.map { .notSaved($0.message) } ?? listed, key, turn)
            } catch {
                show(.failed(error as? MCPToolListError ?? .failed), key, turn)
            }
        }
    }

    private func isLatest(_ key: String, _ turn: Int) -> Bool { state.withLock { $0.turns[key] == turn } }

    private func show(_ listing: Listing, _ key: String, _ turn: Int) {
        let changed = state.withLock { state -> (@Sendable () -> Void)? in
            guard state.turns[key] == turn else { return nil }
            state.listings[key] = listing
            return state.changed
        }
        changed?()
    }

    func note(_ name: String, _ agent: SessionAgent, checked: Bool) -> String {
        switch state.withLock({ $0.listings[Self.key(name, agent)] }) {
        case nil: return checked ? "…" : tr("勾上后列出它的工具", "Check it to list its tools")
        case .listing: return tr("正在列出工具…", "Listing its tools…")
        case let .listed(readOnly, total) where readOnly == 0:
            return tr("\(total) 个工具都不是只读的，不会给 AI 对话", "None of its \(total) tools is read-only: none goes to the AI chat")
        case let .listed(readOnly, total): return tr("\(readOnly) 个只读工具（共 \(total) 个）", "\(readOnly) read-only tools (of \(total))")
        case let .failed(error): return Self.describe(error)
        case let .notSaved(why): return why
        }
    }

    static func describe(_ error: MCPToolListError) -> String {
        switch error {
        case let .notFound(command): return tr("找不到 \(command)", "\(command) not found")
        case .timedOut: return tr("列出工具超时", "Listing its tools timed out")
        case .signInNeeded: return tr("它要登录，这种服务器暂不支持", "It needs a sign-in: such servers aren't supported yet")
        case .unsupported: return tr("这种连接方式（SSE）暂不支持", "This connection (SSE) isn't supported yet")
        case .failed: return tr("没能列出它的工具", "Couldn't list its tools")
        }
    }
}

extension SettingsSchema {
    static let mcpField = "ai.mcp"

    mutating func mcpFields(_ fields: inout [Field]) {
        guard let mcpServers, let agent = config.ai.agent else { return }
        let help = tr(
            "勾上的服务器，AI 对话只能用它的只读工具（搜索、读取），发送、修改的工具一律不给。服务器取自 \(agent.displayName) 自己的设置。",
            "A checked server gives the AI chat its read-only tools only (search, read), never one that sends or changes anything. The servers come from \(agent.displayName)'s own settings."
        )
        var list = Field(id: Self.mcpField, kind: .items, label: tr("MCP 服务器", "MCP Servers"), help: help)
        guard MCPServers.supports(agent) else {
            list.status = tr("\(agent.displayName) 的会话暂时不能用 MCP 服务器。", "\(agent.displayName)'s session can't use MCP servers yet.")
            return add(list, to: &fields)
        }
        let checked = config.sessionMCP[agent.rawValue] ?? [:]
        guard let servers = mcpServers.servers(agent), !servers.isEmpty else {
            let none = tr("\(agent.displayName) 的设置里没有 MCP 服务器。", "No MCP servers in \(agent.displayName)'s settings.")
            list.status = mcpServers.servers(agent) == nil ? "…" : none
            return add(list, to: &fields)
        }
        list.items = servers.map { mcpItem($0.name, agent, isOn: checked[$0.name] != nil, mcpServers) }
        add(list, to: &fields)
    }

    private mutating func mcpItem(_ name: String, _ agent: SessionAgent, isOn: Bool, _ servers: MCPServerSettings) -> SettingsDocument.Item
    {
        let store = store
        let on = toggle("\(Self.mcpField).\(name)", name, nil, isOn)
        setters[on.id] = { value in
            let isOn = Self.bool(value)
            store.config.check(isOn ? [] : nil, mcp: name, agent)
            if isOn { servers.check(name, agent) } else { servers.drop(name, agent) }
        }
        var item = SettingsDocument.Item(id: name, title: name, detail: servers.note(name, agent, checked: isOn), actions: [])
        item.fields = [on]
        return item
    }
}

extension Config {
    mutating func check(_ tools: [String]?, mcp name: String, _ agent: SessionAgent) {
        var servers = sessionMCP[agent.rawValue] ?? [:]
        servers[name] = tools
        sessionMCP[agent.rawValue] = servers.isEmpty ? nil : servers
    }
}

extension SettingsService {
    public var mcpServers: MCPServerSettings? {
        get { hooks.withLock { $0.mcpServers } }
        set {
            newValue?.attach(
                changed: { [weak self] in self?.statusesChanged() },
                isChecked: { [weak self] agent, name in self?.isChecked(agent, name) ?? false },
                keep: { [weak self] in self?.keepTools($0, $1, $2, isLatest: $3) ?? nil })
            hooks.withLock { $0.mcpServers = newValue }
        }
    }

    private func isChecked(_ agent: SessionAgent, _ name: String) -> Bool {
        locked { store.config.sessionMCP[agent.rawValue]?[name] != nil }
    }

    private func keepTools(_ agent: SessionAgent, _ name: String, _ tools: [String], isLatest: () -> Bool) -> SettingsProblem? {
        changing {
            guard isLatest(), let now = store.config.sessionMCP[agent.rawValue]?[name], now != tools else { return nil }
            let saved = saving(nil) {
                store.config.check(tools, mcp: name, agent)
                return nil
            }
            guard case let .failure(problem) = saved else { return nil }
            return problem
        }
    }
}

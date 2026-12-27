import Foundation

public struct MCPServer: Equatable, Sendable {
    public enum Transport: Equatable, Sendable {
        case stdio(command: String, args: [String], env: [String: String])
        case http(url: String, headers: [String: String], sse: Bool)
    }

    public var name: String
    public var transport: Transport

    public init(name: String, transport: Transport) {
        self.name = name
        self.transport = transport
    }

    public var command: String? { if case let .stdio(command, _, _) = transport { command } else { nil } }
    public var args: [String] { if case let .stdio(_, args, _) = transport { args } else { [] } }
    public var env: [String: String] { if case let .stdio(_, _, env) = transport { env } else { [:] } }
    public var url: String? { if case let .http(url, _, _) = transport { url } else { nil } }

    func entry(typed: Bool) -> [String: Any] {
        switch transport {
        case let .stdio(command, args, env):
            var entry: [String: Any] = ["command": command, "args": args]
            if !env.isEmpty { entry["env"] = env }
            if typed { entry["type"] = "stdio" }
            return entry
        case let .http(url, headers, sse):
            var entry: [String: Any] = ["url": url]
            if !headers.isEmpty { entry["headers"] = headers }
            if typed { entry["type"] = sse ? "sse" : "http" }
            return entry
        }
    }
}

public struct SessionMCP: Equatable, Sendable {
    public struct Server: Equatable, Sendable {
        public var server: MCPServer
        public var tools: [String]

        public init(server: MCPServer, tools: [String]) {
            self.server = server
            self.tools = tools
        }
    }

    public var servers: [Server]

    public init(_ servers: [Server] = []) {
        self.servers = servers.map { Server(server: $0.server, tools: $0.tools.filter(Self.isToolName)) }.filter { !$0.tools.isEmpty }
    }

    static func isToolName(_ name: String) -> Bool {
        !name.isEmpty
            && name.unicodeScalars.allSatisfy { CharacterSet.alphanumerics.contains($0) && $0.isASCII || "_-.".unicodeScalars.contains($0) }
    }

    public static let none = SessionMCP()

    public var isEmpty: Bool { servers.isEmpty }

    public static func of(_ agent: SessionAgent, checked: [String: [String]], found: [MCPServer]) -> SessionMCP {
        SessionMCP(found.compactMap { server in checked[server.name].map { Server(server: server, tools: $0) } })
    }

    public var claudeConfig: String {
        Self.json(["mcpServers": Dictionary(uniqueKeysWithValues: servers.map { ($0.server.name, $0.server.entry(typed: true)) })])
    }

    public var claudeTools: [String] {
        servers.flatMap { server in
            let name = String(
                server.server.name.unicodeScalars.map {
                    $0.isASCII && (CharacterSet.alphanumerics.contains($0) || $0 == "_" || $0 == "-") ? Character($0) : "_"
                })
            return server.tools.map { "mcp__\(name)__\($0)" }
        }
    }

    public var kiroTools: [String] {
        servers.flatMap { server in server.tools.map { "@\(server.server.name)/\($0)" } }
    }

    var kiroServers: [String: Any] {
        Dictionary(uniqueKeysWithValues: servers.map { ($0.server.name, $0.server.entry(typed: false)) })
    }

    func codexServers(_ configured: [String: Any]) -> [String: Any] {
        let kept = Dictionary(uniqueKeysWithValues: servers.map { ($0.server.name, $0.tools) })
        var result: [String: Any] = [:]
        for (name, server) in configured {
            let server = server as? [String: Any] ?? [:]
            var entry: [String: Any] = ["enabled": false]
            if let tools = kept[name] { entry = ["enabled": true, "enabled_tools": tools] }
            for key in ["url", "command"] { if let value = server[key] as? String { entry[key] = value } }
            result[name] = entry
        }
        return result
    }

    static func json(_ object: Any) -> String {
        let data = (try? JSONSerialization.data(withJSONObject: object, options: [.sortedKeys, .prettyPrinted])) ?? Data("{}".utf8)
        return String(decoding: data, as: UTF8.self) + "\n"
    }
}

public enum MCPServers {
    public static func supports(_ agent: SessionAgent) -> Bool { agent != .antigravity }

    public static func found(
        _ agent: SessionAgent, environment: [String: String] = ProcessInfo.processInfo.environment,
        home: URL = CorePaths.home
    ) -> [MCPServer] {
        func folder(_ variable: String, _ fallback: String) -> URL {
            let set = environment[variable].map { ($0 as NSString).expandingTildeInPath } ?? ""
            return set.isEmpty ? home.appendingPathComponent(fallback, isDirectory: true) : URL(fileURLWithPath: set, isDirectory: true)
        }
        switch agent {
        case .claude:
            let file =
                environment["CLAUDE_CONFIG_DIR"].map { _ in folder("CLAUDE_CONFIG_DIR", ".claude") }
                .map { $0.appendingPathComponent(".claude.json") } ?? home.appendingPathComponent(".claude.json")
            return fromJSON(try? Data(contentsOf: file))
        case .kiro:
            return fromJSON(try? Data(contentsOf: home.appendingPathComponent(".kiro/settings/mcp.json")))
        case .codex:
            let file = folder("CODEX_HOME", ".codex").appendingPathComponent("config.toml")
            return fromTOML((try? String(contentsOf: file, encoding: .utf8)) ?? "")
        case .antigravity:
            return []
        }
    }

    static func fromJSON(_ data: Data?) -> [MCPServer] {
        guard let data, let object = try? OutsideJSON.object(with: data) as? [String: Any],
            let servers = object["mcpServers"] as? [String: Any]
        else { return [] }
        return servers.compactMap { name, value in
            guard let entry = value as? [String: Any], entry["disabled"] as? Bool != true else { return nil }
            return server(name, entry)
        }.sorted { $0.name < $1.name }
    }

    static func server(_ name: String, _ entry: [String: Any]) -> MCPServer? {
        let strings = { (key: String) in (entry[key] as? [String: Any] ?? [:]).compactMapValues { $0 as? String } }
        if let command = entry["command"] as? String, !command.isEmpty {
            return MCPServer(name: name, transport: .stdio(command: command, args: entry["args"] as? [String] ?? [], env: strings("env")))
        }
        if let url = entry["url"] as? String, !url.isEmpty {
            let type = (entry["type"] as? String ?? entry["transport"] as? String ?? "").lowercased()
            return MCPServer(name: name, transport: .http(url: url, headers: strings("headers"), sse: type == "sse"))
        }
        return nil
    }

    static func fromTOML(_ text: String) -> [MCPServer] {
        var entries: [String: [String: Any]] = [:]
        var order: [String] = []
        var table: (name: String, sub: String?)?
        for line in TOMLLine.logicalLines(text) {
            if line.hasPrefix("[") {
                let header = line.firstIndex(of: "]").map { String(line[..<$0]) } ?? line
                let path = TOMLLine.keyPath(String(header.trimmingCharacters(in: CharacterSet(charactersIn: "[] "))))
                guard path.count >= 2, path[0] == "mcp_servers" else { table = nil; continue }
                table = (path[1], path.count > 2 ? path[2] : nil)
                if entries[path[1]] == nil { entries[path[1]] = [:]; order.append(path[1]) }
                continue
            }
            guard let current = table, let (key, value) = TOMLLine.pair(line) else { continue }
            if let sub = current.sub {
                var map = entries[current.name]?[sub] as? [String: Any] ?? [:]
                map[key] = value
                entries[current.name]?[sub] = map
            } else {
                entries[current.name]?[key] = value
            }
        }
        return order.compactMap { name in
            guard var entry = entries[name], entry["enabled"] as? Bool != false else { return nil }
            if let headers = entry["http_headers"] { entry["headers"] = headers }
            return server(name, entry)
        }.sorted { $0.name < $1.name }
    }
}

enum TOMLLine {
    static func logicalLines(_ text: String) -> [String] {
        var lines: [String] = [], pending = "", multiline: String?
        for raw in text.components(separatedBy: .newlines) {
            if let open = multiline { if raw.contains(open) { multiline = nil }; continue }
            if let open = ["\"\"\"", "'''"].first(where: { raw.components(separatedBy: $0).count == 2 }) { multiline = open; continue }
            let line = withoutComment(raw).trimmingCharacters(in: .whitespaces)
            if line.isEmpty { continue }
            pending += pending.isEmpty ? line : " " + line
            if pending.hasPrefix("[") || depth(pending) <= 0 { lines.append(pending); pending = "" }
        }
        if !pending.isEmpty { lines.append(pending) }
        return lines
    }

    static func depth(_ text: String) -> Int {
        var depth = 0, quote: Character?
        for character in text {
            if let open = quote { if character == open { quote = nil }; continue }
            switch character {
            case "\"", "'": quote = character
            case "[", "{": depth += 1
            case "]", "}": depth -= 1
            default: continue
            }
        }
        return depth
    }

    static func withoutComment(_ line: String) -> String {
        var quote: Character?
        for index in line.indices {
            let character = line[index]
            if let open = quote { if character == open { quote = nil }; continue }
            if character == "\"" || character == "'" { quote = character } else if character == "#" { return String(line[..<index]) }
        }
        return line
    }

    static func keyPath(_ text: String) -> [String] {
        var parts: [String] = []
        var current = "", quote: Character?
        for character in text {
            if let open = quote {
                if character == open { quote = nil } else { current.append(character) }
            } else if character == "\"" || character == "'" {
                quote = character
            } else if character == "." {
                parts.append(current.trimmingCharacters(in: .whitespaces)); current = ""
            } else {
                current.append(character)
            }
        }
        parts.append(current.trimmingCharacters(in: .whitespaces))
        return parts
    }

    static func pair(_ line: String) -> (String, Any)? {
        guard let equals = line.firstIndex(of: "=") else { return nil }
        let key = keyPath(String(line[..<equals])).joined(separator: ".")
        var scanner = Substring(line[line.index(after: equals)...])
        guard let value = Self.value(&scanner) else { return nil }
        return (key, value)
    }

    private static func skipSpaces(_ text: inout Substring) {
        while let first = text.first, first == " " || first == "\t" { text.removeFirst() }
    }

    private static func string(_ text: inout Substring, quote first: Character) -> String? {
        text.removeFirst()
        var result = ""
        while let character = text.first {
            text.removeFirst()
            if character == first { return result }
            if character == "\\" && first == "\"", let escaped = text.first {
                text.removeFirst()
                result.append(["n": "\n", "t": "\t"][escaped] ?? escaped)
            } else {
                result.append(character)
            }
        }
        return nil
    }

    static func value(_ text: inout Substring) -> Any? {
        skipSpaces(&text)
        guard let first = text.first else { return nil }
        switch first {
        case "\"", "'":
            return string(&text, quote: first)
        case "[":
            text.removeFirst()
            var items: [Any] = []
            while true {
                skipSpaces(&text)
                if text.first == "]" { text.removeFirst(); return items }
                guard let item = value(&text) else { return nil }
                items.append(item)
                skipSpaces(&text)
                if text.first == "," { text.removeFirst() }
            }
        case "{":
            text.removeFirst()
            var table: [String: Any] = [:]
            while true {
                skipSpaces(&text)
                if text.first == "}" { text.removeFirst(); return table }
                guard let equals = text.firstIndex(of: "=") else { return nil }
                let key = keyPath(String(text[..<equals])).joined(separator: ".")
                text = text[text.index(after: equals)...]
                guard let item = value(&text) else { return nil }
                table[key] = item
                skipSpaces(&text)
                if text.first == "," { text.removeFirst() }
            }
        default:
            let word = text.prefix { !",]} \t#".contains($0) }
            guard !word.isEmpty else { return nil }
            text = text.dropFirst(word.count)
            if word == "true" { return true }
            if word == "false" { return false }
            return Double(word) ?? String(word)
        }
    }
}

extension ClaudeSessionStore {
    public func writeMCP(_ files: [SessionFile]) throws {
        for file in files {
            let url = directory.appendingPathComponent(file.path)
            guard !file.content.isEmpty else { try? FileManager.default.removeItem(at: url); continue }
            try SystemFileOps.writeCredential(Data(file.content.utf8), to: url)
        }
    }

    private static let mcpWriting = NSLock()

    func writeMCP<T>(_ files: [SessionFile], while current: () -> Bool, then start: (Result<Void, any Error>) -> T) -> T {
        Self.mcpWriting.lock()
        defer { Self.mcpWriting.unlock() }
        return start(current() ? Result { try writeMCP(files) } : .success(()))
    }
}

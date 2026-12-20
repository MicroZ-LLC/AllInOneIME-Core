import Foundation
#if canImport(FoundationNetworking)
import FoundationNetworking
#endif

public struct MCPTool: Equatable, Sendable {
    public var name: String
    public var readOnly: Bool

    public init(name: String, readOnly: Bool) {
        self.name = name
        self.readOnly = readOnly
    }

    init?(_ object: Any) {
        guard let tool = object as? [String: Any], let name = tool["name"] as? String, !name.isEmpty else { return nil }
        let annotations = tool["annotations"] as? [String: Any]
        self.init(name: name, readOnly: annotations?["readOnlyHint"] as? Bool == true)
    }
}

public enum MCPToolListError: Error, Equatable, Sendable {
    case notFound(String)
    case failed
    case timedOut
    case signInNeeded
    case unsupported
}

public enum MCPToolList {
    public static let timeout: Duration = .seconds(20)
    public static let session = URLSession(configuration: .ephemeral, delegate: SameHostRedirects(), delegateQueue: nil)
    static let protocolVersion = "2025-06-18"

    public static func list(_ server: MCPServer, processes: any ProcessLauncher = Platform.current.processes,
                            session: URLSession = MCPToolList.session, timeout: Duration = MCPToolList.timeout) async throws -> [MCPTool] {
        switch server.transport {
        case let .stdio(command, args, env):
            return try await stdio(command: command, args: args, env: env, processes: processes, timeout: timeout)
        case let .http(url, headers, sse):
            guard !sse, let url = URL(string: url) else { throw MCPToolListError.unsupported }
            return try await http(url: url, headers: headers, session: session, timeout: timeout)
        }
    }

    static func request(_ id: Int, _ method: String, _ params: [String: Any] = [:]) -> Data {
        let object: [String: Any] = ["jsonrpc": "2.0", "id": id, "method": method, "params": params]
        return (try? JSONSerialization.data(withJSONObject: object, options: .sortedKeys)) ?? Data()
    }

    static let initialized = Data(#"{"jsonrpc":"2.0","method":"notifications/initialized"}"#.utf8)

    static var initializeParams: [String: Any] {
        ["protocolVersion": protocolVersion, "capabilities": [String: Any](),
         "clientInfo": ["name": "allinoneime", "version": "1"]]
    }

    private static func stdio(command: String, args: [String], env: [String: String], processes: any ProcessLauncher,
                              timeout: Duration) async throws -> [MCPTool] {
        let environment = processes.environment.merging(processes.loginEnvironment) { $1 }.merging(env) { $1 }
        let executable = command.contains("/") ? URL(fileURLWithPath: (command as NSString).expandingTildeInPath)
            : CommandRunner.resolve(command, path: environment["PATH"])
        guard let executable, FileManager.default.isExecutableFile(atPath: executable.path) else {
            throw MCPToolListError.notFound(command)
        }
        let input = Pipe(), output = Pipe()
        let reader = MCPLineReader()
        output.fileHandleForReading.readabilityHandler = { handle in
            let data = handle.availableData
            if data.isEmpty { handle.readabilityHandler = nil; reader.finish() } else { reader.add(data) }
        }
        let process: any LaunchedProcess
        do {
            process = try processes.launch(LaunchSpec(executable: executable, arguments: args, environment: environment,
                                                      standardInput: .pipe(input), standardOutput: .pipe(output),
                                                      standardError: .null))
        } catch {
            throw MCPToolListError.failed
        }
        let writer = PipeWriter(input.fileHandleForWriting)
        defer {
            output.fileHandleForReading.readabilityHandler = nil
            writer.stop()
            process.kill()
        }
        let send: @Sendable (Data) -> Void = { line in writer.write(line + Data("\n".utf8)) }
        return try await withTimeout(timeout) {
            try await converse(send: send, answers: reader.lines)
        }
    }

    static func converse(send: @Sendable (Data) -> Void, answers: AsyncStream<Data>) async throws -> [MCPTool] {
        send(request(1, "initialize", initializeParams))
        var tools: [MCPTool] = []
        var next = 2, awaited = 1
        for await line in answers {
            guard let message = (try? OutsideJSON.object(with: line)) as? [String: Any], message["method"] == nil,
                  let id = message["id"] as? Int, id == awaited else { continue }
            if message["error"] != nil { throw MCPToolListError.failed }
            let result = message["result"] as? [String: Any] ?? [:]
            if id == 1 {
                send(initialized)
            } else {
                tools += (result["tools"] as? [Any] ?? []).compactMap(MCPTool.init)
                guard let cursor = result["nextCursor"] as? String, !cursor.isEmpty else { return tools }
            }
            let cursor = id == 1 ? nil : result["nextCursor"] as? String
            send(request(next, "tools/list", cursor.map { ["cursor": $0] } ?? [:]))
            (awaited, next) = (next, next + 1)
        }
        throw MCPToolListError.failed
    }

    private static func http(url: URL, headers: [String: String], session: URLSession, timeout: Duration) async throws -> [MCPTool] {
        try await withTimeout(timeout) {
            var sessionID: String?
            func post(_ body: Data, answering id: Int?) async throws -> [String: Any]? {
                var request = URLRequest(url: url)
                request.httpMethod = "POST"
                request.httpBody = body
                request.setValue("application/json", forHTTPHeaderField: "Content-Type")
                request.setValue("application/json, text/event-stream", forHTTPHeaderField: "Accept")
                request.setValue(protocolVersion, forHTTPHeaderField: "MCP-Protocol-Version")
                for (name, value) in headers { request.setValue(value, forHTTPHeaderField: name) }
                if let sessionID { request.setValue(sessionID, forHTTPHeaderField: "Mcp-Session-Id") }
                let (bytes, response) = try await HTTPStream.bytes(for: request, session: session, redirect: { next in
                    next.url.map { SameHostRedirects.allows(from: url, to: $0) } == true ? next : nil
                })
                let status = (response as? HTTPURLResponse)?.statusCode ?? 0
                if status == 401 || status == 403 { throw MCPToolListError.signInNeeded }
                guard (200..<300).contains(status) else { throw MCPToolListError.failed }
                if let id = (response as? HTTPURLResponse)?.value(forHTTPHeaderField: "Mcp-Session-Id") { sessionID = id }
                return try await answer(in: bytes, sse: response.mimeType == "text/event-stream", id: id)
            }
            guard let opened = try await post(request(1, "initialize", initializeParams), answering: 1), opened["result"] != nil else {
                throw MCPToolListError.failed
            }
            _ = try? await post(initialized, answering: nil)
            var tools: [MCPTool] = [], cursor: String?, id = 2
            repeat {
                guard let answer = try await post(request(id, "tools/list", cursor.map { ["cursor": $0] } ?? [:]), answering: id),
                      let result = answer["result"] as? [String: Any] else { throw MCPToolListError.failed }
                tools += (result["tools"] as? [Any] ?? []).compactMap(MCPTool.init)
                cursor = (result["nextCursor"] as? String).flatMap { $0.isEmpty ? nil : $0 }
                id += 1
            } while cursor != nil && id < 50
            return tools
        }
    }

    static func answer(in body: HTTPStream.Body, sse: Bool, id: Int?) async throws -> [String: Any]? {
        guard let id else { return nil }
        guard sse else {
            var data = Data()
            for try await byte in body { data.append(byte) }
            return message(in: data)
        }
        var stream = Events()
        for try await byte in body {
            guard let message = stream.read(byte), message["method"] == nil, message["id"] as? Int == id else { continue }
            return message
        }
        guard let last = stream.finish(), last["method"] == nil, last["id"] as? Int == id else { return nil }
        return last
    }

    static func message(in data: Data) -> [String: Any]? {
        if let object = try? OutsideJSON.object(with: data) as? [String: Any] { return object }
        var stream = Events(), last: [String: Any]?
        for byte in data {
            if let message = stream.read(byte) { last = message }
        }
        return stream.finish() ?? last
    }

    private struct Events {
        private var line = Data()
        private var event = Data()
        private var afterCR = false

        mutating func read(_ byte: UInt8) -> [String: Any]? {
            defer { afterCR = byte == 13 }
            if byte == 10 && afterCR { return nil }
            guard byte == 10 || byte == 13 else {
                line.append(byte)
                return nil
            }
            guard !line.isEmpty else {
                defer { event = Data() }
                guard !event.isEmpty else { return nil }
                return try? OutsideJSON.object(with: event) as? [String: Any]
            }
            defer { line.removeAll(keepingCapacity: true) }
            if line.starts(with: "data:".utf8) {
                let value = line.dropFirst(5)
                event.append(value.dropFirst(value.first == 32 ? 1 : 0))
                event.append(10)
            }
            return nil
        }

        mutating func finish() -> [String: Any]? {
            read(13) ?? read(13)
        }
    }

    static func withTimeout<T: Sendable>(_ timeout: Duration, _ work: @escaping @Sendable () async throws -> T) async throws -> T {
        try await withThrowingTaskGroup(of: T.self) { group in
            group.addTask { try await work() }
            group.addTask {
                try await Task.sleep(for: timeout)
                throw MCPToolListError.timedOut
            }
            defer { group.cancelAll() }
            guard let first = try await group.next() else { throw MCPToolListError.failed }
            return first
        }
    }
}

final class MCPLineReader: @unchecked Sendable {
    private let lock = NSLock()
    private var buffer = Data()
    private let continuation: AsyncStream<Data>.Continuation
    let lines: AsyncStream<Data>

    init() { (lines, continuation) = AsyncStream<Data>.makeStream() }

    func add(_ data: Data) {
        lock.lock()
        buffer += data
        var found: [Data] = []
        while let newline = buffer.firstIndex(of: 0x0A) {
            found.append(buffer[buffer.startIndex..<newline])
            buffer = Data(buffer[buffer.index(after: newline)...])
        }
        lock.unlock()
        for line in found { continuation.yield(line) }
    }

    func finish() { continuation.finish() }
}

final class SameHostRedirects: NSObject, URLSessionTaskDelegate, Sendable {
    func urlSession(_ session: URLSession, task: URLSessionTask, willPerformHTTPRedirection response: HTTPURLResponse,
                    newRequest request: URLRequest) async -> URLRequest? {
        guard let orig = task.originalRequest?.url, let next = request.url, Self.allows(from: orig, to: next) else { return nil }
        return request
    }

    static func allows(from orig: URL, to next: URL) -> Bool {
        guard let origScheme = orig.scheme?.lowercased(), let nextScheme = next.scheme?.lowercased(),
              origScheme == nextScheme,
              let origHost = orig.host?.lowercased(), let nextHost = next.host?.lowercased(),
              origHost == nextHost else { return false }
        return effectivePort(orig, scheme: origScheme) == effectivePort(next, scheme: nextScheme)
    }

    private static func effectivePort(_ url: URL, scheme: String) -> Int? {
        if let port = url.port { return port }
        switch scheme {
        case "https": return 443
        case "http": return 80
        default: return nil
        }
    }
}

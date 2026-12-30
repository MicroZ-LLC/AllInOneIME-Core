import Foundation
#if canImport(FoundationNetworking)
import FoundationNetworking
#endif

public struct ConverseRequest: Encodable, Equatable, Sendable {
    public struct Text: Encodable, Equatable, Sendable {
        public var text: String
        public init(_ text: String) { self.text = text }
    }

    public struct Message: Encodable, Equatable, Sendable {
        public var role: String
        public var content: [Text]
        public var images: [PromptImage] = []

        public init(role: String, text: String) {
            self.role = role
            self.content = [Text(text)]
        }

        private enum Keys: String, CodingKey { case role, content }

        private struct ImageBlock: Encodable {
            struct Image: Encodable {
                struct Source: Encodable { var bytes: String }
                var format: String
                var source: Source
            }

            var image: Image
        }

        public func encode(to encoder: Encoder) throws {
            var container = encoder.container(keyedBy: Keys.self)
            try container.encode(role, forKey: .role)
            var blocks = container.nestedUnkeyedContainer(forKey: .content)
            for image in images {
                try blocks.encode(ImageBlock(image: .init(format: image.format, source: .init(bytes: image.base64))))
            }
            for text in content { try blocks.encode(text) }
        }
    }

    public struct InferenceConfig: Encodable, Equatable, Sendable {
        public var maxTokens: Int?
        public var temperature: Double?
    }

    public struct ModelFields: Encodable, Equatable, Sendable {
        public struct Thinking: Encodable, Equatable, Sendable {
            public var type: String
        }

        public var thinking: Thinking?
    }

    public var system: [Text]
    public var messages: [Message]
    public var inferenceConfig: InferenceConfig
    public var additionalModelRequestFields: ModelFields?
}

public enum BedrockStreamEvent: Equatable, Sendable {
    case textDelta(String)
    case textReplaced(String)
    case messageStop(reason: String?)
    case metadata(latencyMs: Int?, inputTokens: Int?, outputTokens: Int?)

    func apply(to text: inout String) -> Bool {
        switch self {
        case let .textDelta(delta): text += delta
        case let .textReplaced(whole): text = whole
        case .messageStop, .metadata: return false
        }
        return true
    }
}

public enum BedrockError: Error, LocalizedError, Equatable {
    case invalidRegion(String)
    case http(status: Int, type: String?, message: String)
    case stream(type: String, message: String)
    case invalidResponse(String)
    case modelNotInRegion(model: String, region: String)

    public var errorDescription: String? {
        switch self {
        case let .invalidRegion(r):
            return "无效的 region：\(r)"
        case let .http(status, type, message):
            return "Bedrock \(type ?? "HTTP \(status)")：\(message)"
        case let .stream(type, message):
            return "Bedrock \(type)：\(message)"
        case let .invalidResponse(detail):
            return "Bedrock 响应无法解析：\(detail)"
        case let .modelNotInRegion(model, region):
            return "Bedrock 在 \(region) 不提供 \(model)"
        }
    }
}

public struct BedrockClient: Sendable {
    public var session: URLSession { sessions.current }
    private let sessions: RenewingSession
    let temperatureSupport: TemperatureSupport
    let warmth: ConnectionWarmth
    let streaming: StreamingSupport

    public init() {
        #if canImport(FoundationNetworking)
        let sessions = Self.ownSessions
        #else
        let sessions = RenewingSession { Self.makeSession(delegate: $0) }
        #endif
        self.init(sessions: sessions, temperatureSupport: .shared, warmth: ConnectionWarmth(succeeded: .shared), streaming: .shared)
    }

    static func patient(longest: TimeInterval) -> BedrockClient {
        #if canImport(FoundationNetworking)
        let sessions = ownPatientSessions
        #else
        let sessions = RenewingSession { makeSession(delegate: $0, longest: longest) }
        #endif
        return BedrockClient(
            sessions: sessions, temperatureSupport: .shared, warmth: ConnectionWarmth(succeeded: .shared), streaming: .shared)
    }

    public init(session: URLSession) {
        self.init(session: session, temperatureSupport: TemperatureSupport(file: nil))
    }

    init(
        session: URLSession, temperatureSupport: TemperatureSupport, warmOrigins: WarmOrigins = WarmOrigins(file: nil),
        streaming: StreamingSupport = StreamingSupport()
    ) {
        self.init(
            sessions: RenewingSession(session), temperatureSupport: temperatureSupport, warmth: ConnectionWarmth(succeeded: warmOrigins),
            streaming: streaming)
    }

    init(session: URLSession, warmth: ConnectionWarmth) {
        self.init(
            sessions: RenewingSession(session), temperatureSupport: TemperatureSupport(file: nil), warmth: warmth,
            streaming: StreamingSupport())
    }

    init(
        sessions: RenewingSession, temperatureSupport: TemperatureSupport = TemperatureSupport(file: nil),
        warmth: ConnectionWarmth = ConnectionWarmth(), streaming: StreamingSupport = StreamingSupport()
    ) {
        self.sessions = sessions
        self.temperatureSupport = temperatureSupport
        self.warmth = warmth
        self.streaming = streaming
    }

    #if canImport(FoundationNetworking)
    private static let ownSessions = RenewingSession { makeSession(delegate: $0) }
    private static let ownPatientSessions = RenewingSession { makeSession(delegate: $0, longest: ScriptMaker.longestAnswer) }
    #endif

    public static func makeSession(delegate: URLSessionDelegate? = nil, longest: TimeInterval = 120) -> URLSession {
        let configuration = URLSessionConfiguration.ephemeral
        configuration.requestCachePolicy = .reloadIgnoringLocalCacheData
        configuration.urlCache = nil
        configuration.httpCookieStorage = nil
        #if canImport(Darwin)
        configuration.waitsForConnectivity = false
        #endif
        configuration.timeoutIntervalForResource = longest
        return URLSession(configuration: configuration, delegate: delegate, delegateQueue: nil)
    }

    public static func endpoint(region: String, modelId: String) throws -> URL {
        let model = SigV4Signer.uriEncode(modelId)
        guard let url = URL(string: try origin(region: region).absoluteString + "/model/\(model)/converse-stream") else {
            throw BedrockError.invalidRegion(region)
        }
        return url
    }

    public static func origin(region: String) throws -> URL {
        guard AWSRegion.isValid(region), let url = URL(string: "https://bedrock-runtime.\(region).amazonaws.com") else {
            throw BedrockError.invalidRegion(region)
        }
        return url
    }

    public static func makeRequest(
        _ body: ConverseRequest, modelId: String, region: String,
        credentials: AWSCredentials, timeout: TimeInterval, date: Date = Date()
    ) throws -> URLRequest {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.withoutEscapingSlashes]
        let data = try encoder.encode(body)
        var request = URLRequest(url: try endpoint(region: region, modelId: modelId), timeoutInterval: timeout)
        request.httpMethod = "POST"
        request.httpBody = data
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        request.setValue("application/vnd.amazon.eventstream", forHTTPHeaderField: "Accept")
        request.setValue("identity", forHTTPHeaderField: "Accept-Encoding")
        SigV4Signer(credentials: credentials, region: region, service: "bedrock")
            .sign(&request, body: data, date: date)
        return request
    }

    public func converseStream(
        _ body: ConverseRequest, modelId: String, region: String,
        credentials: AWSCredentials, timeout: TimeInterval
    ) -> AsyncThrowingStream<BedrockStreamEvent, Error> {
        converseStream(body, modelId: modelId, region: region, credentials: credentials, timeout: timeout, masking: true)
    }

    func converseStream(
        _ body: ConverseRequest, modelId: String, region: String,
        credentials: AWSCredentials, timeout: TimeInterval, masking: Bool
    ) -> AsyncThrowingStream<BedrockStreamEvent, Error> {
        let (session, warmth) = (session, warmth)
        warmth.sending(to: try? Self.origin(region: region))
        guard body.inferenceConfig.temperature != nil else {
            return Self.converseStream(
                body, modelId: modelId, region: region, credentials: credentials, timeout: timeout,
                session: session, warmth: warmth, masking: masking)
        }
        let adapted = temperatureSupport.adapting(.bedrock, model: modelId) { withoutTemperature in
            var body = body
            if withoutTemperature { body.inferenceConfig.temperature = nil }
            return Self.converseStream(
                body, modelId: modelId, region: region, credentials: credentials, timeout: timeout,
                session: session, warmth: warmth, masking: false)
        }
        return masking ? CredentialMask(credentials.accessKeyId, credentials.sessionToken).hiding(adapted) : adapted
    }

    static func converseStream(
        _ body: ConverseRequest, modelId: String, region: String,
        credentials: AWSCredentials, timeout: TimeInterval, session: URLSession, warmth: ConnectionWarmth? = nil,
        masking: Bool = true
    ) -> AsyncThrowingStream<BedrockStreamEvent, Error> {
        let carried = masking ? CredentialMask(credentials.accessKeyId, credentials.sessionToken) : nil
        return taskStream(hiding: carried, cappingLater: true) { continuation in
            let request = try Self.makeRequest(
                body, modelId: modelId, region: region, credentials: credentials, timeout: timeout)
            let (bytes, response) = try await HTTPStream.bytes(
                for: request, session: session,
                redirect: { _ in nil }, refusesAuthentication: true)
            guard let http = response as? HTTPURLResponse else {
                throw BedrockError.invalidResponse("not an HTTP response")
            }
            guard http.statusCode == 200 else {
                var errorBody = [UInt8]()
                for try await byte in bytes {
                    errorBody.append(byte)
                    if errorBody.count >= 64 * 1024 { break }
                }
                throw Self.httpError(
                    status: http.statusCode,
                    typeHeader: http.value(forHTTPHeaderField: "x-amzn-ErrorType"),
                    body: errorBody)
            }
            warmth?.answered(request.url)
            var decoder = EventStreamDecoder()
            for try await byte in bytes {
                decoder.append(byte)
                while let message = try decoder.next() {
                    if let event = try Self.event(from: message) {
                        continuation.yield(event)
                    }
                }
            }
            if decoder.pendingByteCount > 0 {
                throw BedrockError.invalidResponse("stream ended mid-message")
            }
        }
    }

    private struct DeltaPayload: Decodable {
        struct Delta: Decodable { var text: String? }
        var delta: Delta?
    }

    private struct StopPayload: Decodable { var stopReason: String? }

    private struct MetadataPayload: Decodable {
        struct Usage: Decodable { var inputTokens: Int?; var outputTokens: Int? }
        struct Metrics: Decodable { var latencyMs: Int? }
        var usage: Usage?
        var metrics: Metrics?
    }

    private struct ErrorPayload: Decodable {
        var message: String?
        var Message: String?
        var __type: String?
    }

    public static func event(from message: EventStreamMessage) throws -> BedrockStreamEvent? {
        let decoder = JSONDecoder()
        let payload = Data(message.payload)
        switch message.string(":message-type") {
        case "event":
            switch message.string(":event-type") {
            case "contentBlockDelta":
                let text = try? decoder.decode(DeltaPayload.self, from: payload).delta?.text
                return text.map { .textDelta($0) }
            case "messageStop":
                return .messageStop(reason: try? decoder.decode(StopPayload.self, from: payload).stopReason)
            case "metadata":
                let meta = try? decoder.decode(MetadataPayload.self, from: payload)
                return .metadata(
                    latencyMs: meta?.metrics?.latencyMs,
                    inputTokens: meta?.usage?.inputTokens,
                    outputTokens: meta?.usage?.outputTokens)
            default:
                return nil
            }
        case "exception":
            let body = try? decoder.decode(ErrorPayload.self, from: payload)
            throw BedrockError.stream(
                type: capped(message.string(":exception-type") ?? "Exception", 100),
                message: capped(body?.message ?? body?.Message ?? String(decoding: message.payload.prefix(2000), as: UTF8.self)))
        case "error":
            throw BedrockError.stream(
                type: capped(message.string(":error-code") ?? "Error", 100),
                message: capped(message.string(":error-message") ?? ""))
        default:
            throw BedrockError.invalidResponse("unknown message type \(capped(message.string(":message-type") ?? "nil", 100))")
        }
    }

    static func capped(_ s: String, _ limit: Int = 300) -> String {
        CredentialMask.capsLater ? s : cut(s, limit)
    }

    static func cut(_ s: String, _ limit: Int) -> String {
        s.count <= limit ? s : String(s.prefix(limit)) + "…"
    }

    static let rawBytes = 2048

    static func httpError(status: Int, typeHeader: String?, body: [UInt8]) -> BedrockError {
        let parsed = try? JSONDecoder().decode(ErrorPayload.self, from: Data(body))
        let type =
            (typeHeader?.split(separator: ":").first.map(String.init))
            ?? parsed?.__type.flatMap { $0.split(separator: "#").last.map(String.init) }
        let message =
            parsed?.message ?? parsed?.Message
            ?? String(decoding: body.prefix(rawBytes), as: UTF8.self)
        return .http(status: status, type: type.map { capped($0, 100) }, message: capped(message))
    }
}

import Foundation
#if canImport(FoundationNetworking)
import FoundationNetworking
#endif
import os

final class QHAcceptanceURLProtocol: URLProtocol, @unchecked Sendable {
    enum Mode: Sendable {
        case answer
        case networkError
    }

    private struct State {
        var requests: [String: [URLRequest]] = [:]
        var modes: [String: Mode] = [:]
        var scripted: [String: [String]] = [:]
    }

    private static let state = OSAllocatedUnfairLock(initialState: State())

    static func requests(_ host: String) -> [URLRequest] { state.withLock { $0.requests[host] ?? [] } }
    static func setMode(_ mode: Mode, for host: String) { state.withLock { $0.modes[host] = mode } }
    static func script(_ answers: [String], for host: String) { state.withLock { $0.scripted[host, default: []] += answers } }

    static func session() -> URLSession {
        let configuration = URLSessionConfiguration.ephemeral
        configuration.protocolClasses = [QHAcceptanceURLProtocol.self]
        return URLSession(configuration: configuration)
    }

    static func withBody(_ request: URLRequest) -> URLRequest {
        var request = request
        if request.httpBody == nil, let stream = request.httpBodyStream {
            stream.open()
            var data = Data()
            var buffer = [UInt8](repeating: 0, count: 4096)
            while stream.hasBytesAvailable {
                let n = stream.read(&buffer, maxLength: buffer.count)
                if n <= 0 { break }
                data.append(buffer, count: n)
            }
            stream.close()
            request.httpBody = data
        }
        return request
    }

    static func question(in request: URLRequest) -> String {
        guard let body = request.httpBody,
              let json = try? JSONSerialization.jsonObject(with: body) as? [String: Any],
              let messages = json["messages"] as? [[String: Any]],
              let last = messages.last(where: { $0["role"] as? String == "user" }) else { return "" }
        return last["content"] as? String ?? ""
    }

    override class func canInit(with request: URLRequest) -> Bool { true }
    override class func canonicalRequest(for request: URLRequest) -> URLRequest { request }

    override func startLoading() {
        let request = Self.withBody(self.request)
        let host = request.url?.host ?? ""
        let (mode, number, scripted) = Self.state.withLock { state -> (Mode, Int, String?) in
            state.requests[host, default: []].append(request)
            let scripted = state.scripted[host]?.isEmpty == false ? state.scripted[host]!.removeFirst() : nil
            return (state.modes[host] ?? .answer, state.requests[host]!.count, scripted)
        }
        guard case .answer = mode, let url = request.url,
              let http = HTTPURLResponse(url: url, statusCode: 200, httpVersion: "HTTP/1.1",
                                         headerFields: ["Content-Type": "text/event-stream"]) else {
            client?.urlProtocol(self, didFailWithError: URLError(.notConnectedToInternet))
            return
        }
        let answer = scripted ?? "A\(number): \(Self.question(in: request))"
        client?.urlProtocol(self, didReceive: http, cacheStoragePolicy: .notAllowed)
        let claude = url.path.hasSuffix("/v1/messages")
        var rest = Substring(answer)
        while !rest.isEmpty {
            let piece = String(rest.prefix(700))
            rest = rest.dropFirst(piece.count)
            client?.urlProtocol(self, didLoad: Self.event(claude
                ? ["type": "content_block_delta", "index": 0, "delta": ["type": "text_delta", "text": piece]]
                : ["choices": [["index": 0, "delta": ["content": piece], "finish_reason": NSNull()]]]))
        }
        client?.urlProtocol(self, didLoad: Self.event(claude
            ? ["type": "message_delta", "delta": ["stop_reason": "end_turn"]]
            : ["choices": [["index": 0, "delta": [String: String](), "finish_reason": "stop"]]]))
        if !claude { client?.urlProtocol(self, didLoad: Data("data: [DONE]\n\n".utf8)) }
        client?.urlProtocolDidFinishLoading(self)
    }

    private static func event(_ object: [String: Any]) -> Data {
        let json = (try? JSONSerialization.data(withJSONObject: object)) ?? Data()
        return Data("data: ".utf8) + json + Data("\n\n".utf8)
    }

    override func stopLoading() {}
}

import Foundation
@testable import AllInOneIMECore
#if canImport(Darwin)
import Darwin
#elseif canImport(Glibc)
import Glibc
#elseif os(Windows)
import WinSDK
#endif

final class LocalServer: Sendable {
    enum Step: Sendable {
        case send(String)
        case pause(TimeInterval)
        case staySilent
    }

    private struct State {
        var requests = 0
        var longestSilence: TimeInterval = 0
        var silencesEnded = 0
        var isStopped = false
    }

    let url: URL
    private let started = Date()
    private let answer: @Sendable (_ request: String) -> [Step]
    private let state = Locked(initialState: State())

    var requests: Int { state.withLock { $0.requests } }
    var longestSilence: TimeInterval { state.withLock { $0.longestSilence } }
    var silencesEnded: Int { state.withLock { $0.silencesEnded } }
    private var isStopped: Bool { state.withLock { $0.isStopped } }

    init(answer: @escaping @Sendable (_ request: String) -> [Step]) throws {
        let (listener, port) = try LocalSocket.listening()
        guard let url = URL(string: "http://127.0.0.1:\(port)/start") else {
            listener.end()
            throw LocalSocket.Failure.noAddress
        }
        self.url = url
        self.answer = answer
        Thread.detachNewThread { [self] in accept(from: listener) }
    }

    func stop() { state.withLock { $0.isStopped = true } }

    static func header(bodyLength: Int) -> String {
        "HTTP/1.1 200 OK\r\nContent-Type: text/event-stream\r\nContent-Length: \(bodyLength)\r\nConnection: close\r\n\r\n"
    }

    private func accept(from listener: LocalSocket) {
        defer { listener.end() }
        while !isStopped {
            guard let connection = listener.nextConnection(within: 50) else { continue }
            Thread.detachNewThread { [self] in serve(connection) }
        }
    }

    private func serve(_ connection: LocalSocket) {
        defer { connection.end() }
        guard let request = request(from: connection) else { return }
        state.withLock { $0.requests += 1 }
        var lastSent = started
        for step in answer(request) where !isStopped {
            switch step {
            case let .send(text):
                let silence = Date().timeIntervalSince(lastSent)
                state.withLock { $0.longestSilence = max($0.longestSilence, silence) }
                guard connection.write(text) else { return }
                lastSent = Date()
            case let .pause(seconds):
                Thread.sleep(forTimeInterval: seconds)
            case .staySilent:
                while !isStopped, connection.isOpen(within: 50) {}
                state.withLock { if !$0.isStopped { $0.silencesEnded += 1 } }
            }
        }
    }

    private func request(from connection: LocalSocket) -> String? {
        var received: [UInt8] = []
        while !isStopped {
            guard connection.isReadable(within: 50) else { continue }
            guard let bytes = connection.read() else { return nil }
            received += bytes
            let text = String(decoding: received, as: UTF8.self)
            if text.contains("\r\n\r\n") { return text }
        }
        return nil
    }
}

private struct LocalSocket: Sendable {
    enum Failure: Error { case noSocket, noAddress }

    #if os(Windows)
    typealias Handle = SOCKET
    private static let isReady: Bool = {
        var details = WSADATA()
        return WSAStartup(0x0202, &details) == 0
    }()
    #else
    typealias Handle = Int32
    private static let isReady = true
    #endif

    private let handle: Handle

    private init?(_ handle: Handle) {
        #if os(Windows)
        guard handle != ~0 else { return nil }
        #else
        guard handle >= 0 else { return nil }
        #endif
        self.handle = handle
    }

    static func listening() throws -> (socket: LocalSocket, port: UInt16) {
        #if canImport(Glibc)
        let stream = Int32(SOCK_STREAM.rawValue)
        #else
        let stream = SOCK_STREAM
        #endif
        guard isReady, let listener = LocalSocket(socket(AF_INET, stream, 0)) else { throw Failure.noSocket }
        var address = sockaddr_in()
        let loopback = UInt32(0x7F00_0001).bigEndian
        #if os(Windows)
        address.sin_addr.S_un.S_addr = loopback
        #else
        address.sin_addr.s_addr = loopback
        #endif
        #if canImport(Darwin)
        address.sin_len = UInt8(MemoryLayout<sockaddr_in>.size)
        #endif
        address.sin_family = .init(AF_INET)
        var length = socklen_t(MemoryLayout<sockaddr_in>.size)
        let isListening = withUnsafeMutablePointer(to: &address) { pointer in
            pointer.withMemoryRebound(to: sockaddr.self, capacity: 1) {
                bind(listener.handle, $0, length) == 0 && listen(listener.handle, 16) == 0
                    && getsockname(listener.handle, $0, &length) == 0
            }
        }
        guard isListening else {
            listener.end()
            throw Failure.noAddress
        }
        return (listener, UInt16(bigEndian: address.sin_port))
    }

    func nextConnection(within milliseconds: Int32) -> LocalSocket? {
        guard isReadable(within: milliseconds), let connection = LocalSocket(accept(handle, nil, nil)) else { return nil }
        #if canImport(Darwin)
        var on: Int32 = 1
        setsockopt(connection.handle, SOL_SOCKET, SO_NOSIGPIPE, &on, socklen_t(MemoryLayout<Int32>.size))
        #endif
        return connection
    }

    func isReadable(within milliseconds: Int32) -> Bool {
        #if os(Windows)
        var waiting = WSAPOLLFD(fd: handle, events: Int16(POLLRDNORM), revents: 0)
        return WSAPoll(&waiting, 1, milliseconds) > 0
        #else
        var waiting = pollfd(fd: handle, events: Int16(POLLIN), revents: 0)
        return poll(&waiting, 1, milliseconds) > 0
        #endif
    }

    func isOpen(within milliseconds: Int32) -> Bool {
        !isReadable(within: milliseconds) || read() != nil
    }

    func read() -> ArraySlice<UInt8>? {
        var buffer = [UInt8](repeating: 0, count: 4096)
        let count = buffer.withUnsafeMutableBytes { bytes -> Int in
            #if os(Windows)
            return Int(recv(handle, bytes.baseAddress?.assumingMemoryBound(to: CChar.self), Int32(bytes.count), 0))
            #else
            return recv(handle, bytes.baseAddress, bytes.count, 0)
            #endif
        }
        return count > 0 ? buffer[..<count] : nil
    }

    func write(_ text: String) -> Bool {
        var rest = Array(text.utf8)[...]
        while !rest.isEmpty {
            let count = rest.withUnsafeBytes { bytes -> Int in
                #if os(Windows)
                return Int(send(handle, bytes.baseAddress?.assumingMemoryBound(to: CChar.self), Int32(bytes.count), 0))
                #elseif canImport(Darwin)
                return send(handle, bytes.baseAddress, bytes.count, 0)
                #else
                return send(handle, bytes.baseAddress, bytes.count, Int32(MSG_NOSIGNAL))
                #endif
            }
            guard count > 0 else { return false }
            rest = rest.dropFirst(count)
        }
        return true
    }

    func end() {
        #if os(Windows)
        closesocket(handle)
        #else
        close(handle)
        #endif
    }
}

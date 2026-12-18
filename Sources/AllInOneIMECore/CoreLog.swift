import Foundation
#if os(Windows)
import WinSDK
#endif

/// The core's log: `os.Logger` on Apple platforms (Console, `log stream`; `Platform/Apple/OSLog.swift`), standard error
/// elsewhere. Messages are public: the core logs names and statuses, never keys or what was typed. A part from outside
/// the product (an error's description: a server's words, a path) is marked `\(private: …)` (`Message`): `privacy:
/// .private` in Apple's log, `<private>` everywhere else (standard error, `listen`).
public struct CoreLog: Sendable {
    enum Level: String, Sendable {
        case debug, info, notice, error
    }

    /// A message with parts marked private.
    public struct Message: ExpressibleByStringInterpolation, Sendable {
        /// The message's text in turns, public first: public, private, public, … (an odd count; a part may be empty).
        let runs: [String]

        public init(stringLiteral value: String) { runs = [value] }
        public init(stringInterpolation: Interpolation) { runs = stringInterpolation.runs }
        init(_ text: String) { runs = [text] }

        /// The message with each private part as `<private>`: what is written where nothing can hide a part.
        var visible: String {
            runs.enumerated().map { $0.offset.isMultiple(of: 2) ? $0.element : "<private>" }.joined()
        }

        public struct Interpolation: StringInterpolationProtocol, Sendable {
            var runs = [""]

            public init(literalCapacity: Int, interpolationCount: Int) {}
            public mutating func appendLiteral(_ literal: String) { runs[runs.count - 1] += literal }
            public mutating func appendInterpolation(_ value: some Any) { runs[runs.count - 1] += String(describing: value) }
            /// A part from outside the product: never in the public log.
            public mutating func appendInterpolation(private value: some Any) {
                runs += [String(describing: value), ""]
            }
        }
    }

    private let write: @Sendable (Level, Message) -> Void

    public init(subsystem: String, category: String) {
        let written = Self.writer(subsystem: subsystem, category: category)
        write = { level, message in
            written(level, message)
            Self.heard(message.visible)
        }
    }

    /// Hears every message logged from now on, as written (private parts as `<private>`), until the returned closure is called: the tests', that no
    /// key, token or text typed is ever in one.
    static func listen(_ listener: @escaping @Sendable (String) -> Void) -> @Sendable () -> Void {
        let id = Foundation.UUID()
        listeners.withLock { $0[id] = listener }
        return { listeners.withLock { $0[id] = nil } }
    }

    private static let listeners = Locked<[Foundation.UUID: @Sendable (String) -> Void]>(initialState: [:])

    private static func heard(_ message: String) {
        let listening = listeners.withLock { $0.isEmpty ? [] : Array($0.values) }
        for listener in listening { listener(message) }
    }

    public func debug(_ message: String) { write(.debug, Message(message)) }
    public func info(_ message: String) { write(.info, Message(message)) }
    public func notice(_ message: String) { write(.notice, Message(message)) }
    public func error(_ message: String) { write(.error, Message(message)) }
    public func debug(_ message: Message) { write(.debug, message) }
    public func info(_ message: Message) { write(.info, message) }
    public func notice(_ message: Message) { write(.notice, message) }
    public func error(_ message: Message) { write(.error, message) }

    #if !canImport(Darwin)  // as OSLog.swift: not canImport(os), which the Linux tests' shim of os answers
    static func writer(subsystem: String, category: String) -> @Sendable (Level, Message) -> Void {
        let label = "\(subsystem) [\(category)]"
        return { level, message in write("\(label) \(level.rawValue): \(message.visible)\n") }
    }

    /// To standard error, if there is one. On Windows a program without a console has none (the engine, a GUI program
    /// started at logon or by the text service or the Settings app), and `FileHandle.standardError` traps on a write to
    /// a missing one: written with WriteFile there, or not at all.
    static func write(_ line: String) {
        #if os(Windows)
        guard let handle = GetStdHandle(STD_ERROR_HANDLE), handle != INVALID_HANDLE_VALUE else { return }
        var bytes = Array(line.utf8)
        var written: DWORD = 0
        _ = WriteFile(handle, &bytes, DWORD(bytes.count), &written, nil)
        #else
        FileHandle.standardError.write(Data(line.utf8))
        #endif
    }
    #endif
}

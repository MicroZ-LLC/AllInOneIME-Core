import Foundation
#if os(Windows)
import WinSDK
#endif

public struct CoreLog: Sendable {
    enum Level: String, Sendable {
        case debug, info, notice, error
    }

    public struct Message: ExpressibleByStringInterpolation, Sendable {
        let runs: [String]

        public init(stringLiteral value: String) { runs = [value] }
        public init(stringInterpolation: Interpolation) { runs = stringInterpolation.runs }
        init(_ text: String) { runs = [text] }

        var visible: String {
            runs.enumerated().map { $0.offset.isMultiple(of: 2) ? $0.element : "<private>" }.joined()
        }

        public struct Interpolation: StringInterpolationProtocol, Sendable {
            var runs = [""]

            public init(literalCapacity: Int, interpolationCount: Int) {}
            public mutating func appendLiteral(_ literal: String) { runs[runs.count - 1] += literal }
            public mutating func appendInterpolation(_ value: some Any) { runs[runs.count - 1] += String(describing: value) }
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

    public static func listen(_ listener: @escaping @Sendable (String) -> Void) -> @Sendable () -> Void {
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

    #if !canImport(Darwin)
    static func writer(subsystem: String, category: String) -> @Sendable (Level, Message) -> Void {
        let label = "\(subsystem) [\(category)]"
        return { level, message in write("\(label) \(level.rawValue): \(message.visible)\n") }
    }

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

import Foundation

public protocol KeyValueStore: Sendable {
    func data(forKey key: String) -> Data?
    func string(forKey key: String) -> String?
    func bool(forKey key: String) -> Bool
    func set(_ data: Data, forKey key: String)
    func set(_ string: String, forKey key: String)
    func set(_ bool: Bool, forKey key: String)
    func removeValue(forKey key: String)
}

public final class MemoryKeyValueStore: KeyValueStore {
    private enum Value {
        case data(Data), string(String), bool(Bool)
    }

    private let values = Locked(initialState: [String: Value]())

    public init() {}

    public func data(forKey key: String) -> Data? {
        if case let .data(data)? = values.withLock({ $0[key] }) { return data }
        return nil
    }

    public func string(forKey key: String) -> String? {
        switch values.withLock({ $0[key] }) {
        case let .string(string)?: return string
        case let .bool(bool)?: return bool ? "1" : "0"
        case .data?, nil: return nil
        }
    }

    public func bool(forKey key: String) -> Bool {
        switch values.withLock({ $0[key] }) {
        case let .bool(bool)?: return bool
        case let .string(string)?: return ["true", "yes"].contains(string.lowercased()) || string == "1"
        case .data?, nil: return false
        }
    }

    public func set(_ data: Data, forKey key: String) { values.withLock { $0[key] = .data(data) } }
    public func set(_ string: String, forKey key: String) { values.withLock { $0[key] = .string(string) } }
    public func set(_ bool: Bool, forKey key: String) { values.withLock { $0[key] = .bool(bool) } }
    public func removeValue(forKey key: String) { _ = values.withLock { $0.removeValue(forKey: key) } }
}

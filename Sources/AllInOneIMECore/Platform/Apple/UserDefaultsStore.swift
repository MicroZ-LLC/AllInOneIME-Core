#if canImport(Darwin)
import Foundation

public struct UserDefaultsStore: KeyValueStore, @unchecked Sendable {
    private let defaults: UserDefaults

    public init(_ defaults: UserDefaults = .standard) { self.defaults = defaults }

    public init?(suiteName: String) {
        guard let defaults = UserDefaults(suiteName: suiteName) else { return nil }
        self.defaults = defaults
    }

    public func data(forKey key: String) -> Data? { defaults.data(forKey: key) }
    public func string(forKey key: String) -> String? { defaults.string(forKey: key) }
    public func bool(forKey key: String) -> Bool { defaults.bool(forKey: key) }
    public func set(_ data: Data, forKey key: String) { defaults.set(data, forKey: key) }
    public func set(_ string: String, forKey key: String) { defaults.set(string, forKey: key) }
    public func set(_ bool: Bool, forKey key: String) { defaults.set(bool, forKey: key) }
    public func removeValue(forKey key: String) { defaults.removeObject(forKey: key) }
}
#endif

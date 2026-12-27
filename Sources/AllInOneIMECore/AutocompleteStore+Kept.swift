import Crypto
import Foundation

extension AutocompleteStore {
    struct Found {
        var learning: Autocomplete.Learning?
        var metrics: Autocomplete.Metrics?
        var defaults: any KeyValueStore
    }

    static func kept(in defaults: any KeyValueStore) -> Found {
        var held = Set<String>()
        let learning = kept(Autocomplete.Learning.self, learningKey, in: defaults, held: &held)
        let metrics = kept(Autocomplete.Metrics.self, metricsKey, in: defaults, held: &held)
        return Found(
            learning: learning, metrics: metrics,
            defaults: held.isEmpty ? defaults : HoldingKeyValueStore(inner: defaults, held: held))
    }

    static func kept<T: Decodable>(_ type: T.Type, _ key: String, in defaults: any KeyValueStore, held: inout Set<String>) -> T? {
        if let data = defaults.data(forKey: key) {
            if let value = try? JSONDecoder().decode(type, from: data) { return value }
            let aside = asideKey(key, data)
            if defaults.data(forKey: aside) == nil, defaults.string(forKey: aside) == nil {
                copy(key) { defaults.set(data, forKey: aside) }
            }
            if defaults.data(forKey: aside) != data { held.insert(key) }
        } else if let text = defaults.string(forKey: key) {
            let aside = asideKey(key, Data(text.utf8))
            if defaults.data(forKey: aside) == nil, defaults.string(forKey: aside) == nil {
                copy(key) { defaults.set(text, forKey: aside) }
            }
            if defaults.string(forKey: aside) != text { held.insert(key) }
        }
        if held.contains(key) { StoreFile.log.error("autocomplete: \(key) not decodable and not set aside; not written this run") }
        return nil
    }

    static func asideKey(_ key: String, _ bytes: Data) -> String {
        "\(key).unreadable-" + SHA256.hash(data: bytes).map { String(format: "%02x", $0) }.joined()
    }

    private static func copy(_ key: String, _ set: () -> Void) {
        set()
        StoreFile.log.error("autocomplete: \(key) not decodable; set aside under its own key, starting empty")
    }
}

struct HoldingKeyValueStore: KeyValueStore {
    let inner: any KeyValueStore
    let held: Set<String>

    func data(forKey key: String) -> Data? { inner.data(forKey: key) }
    func string(forKey key: String) -> String? { inner.string(forKey: key) }
    func bool(forKey key: String) -> Bool { inner.bool(forKey: key) }
    func set(_ data: Data, forKey key: String) { if !held.contains(key) { inner.set(data, forKey: key) } }
    func set(_ string: String, forKey key: String) { if !held.contains(key) { inner.set(string, forKey: key) } }
    func set(_ bool: Bool, forKey key: String) { if !held.contains(key) { inner.set(bool, forKey: key) } }
    func removeValue(forKey key: String) { if !held.contains(key) { inner.removeValue(forKey: key) } }
}

import Crypto
import Foundation

extension AutocompleteStore {
    /// What the store finds in `defaults` at its start: the learning and the metrics that decode, and the key-value store
    /// it writes through, which holds back every write to a key whose value it couldn't keep (`HoldingKeyValueStore`).
    struct Found {
        var learning: Autocomplete.Learning?
        var metrics: Autocomplete.Metrics?
        var defaults: any KeyValueStore
    }

    static func kept(in defaults: any KeyValueStore) -> Found {
        var held = Set<String>()
        let learning = kept(Autocomplete.Learning.self, learningKey, in: defaults, held: &held)
        let metrics = kept(Autocomplete.Metrics.self, metricsKey, in: defaults, held: &held)
        return Found(learning: learning, metrics: metrics,
                     defaults: held.isEmpty ? defaults : HoldingKeyValueStore(inner: defaults, held: held))
    }

    /// The value kept under `key` in `defaults`, if there is one that decodes. Anything else there (bytes that don't
    /// decode: cut off, from a version that kept it otherwise; or a value of another type, a string from a hand edit) is
    /// the user's, and copied first to a key of its own beside it (`asideKey`), never removed, so the store's next write
    /// under `key` loses none of it. A copy that doesn't read back as the value (the system didn't keep it) puts `key`
    /// in `held`: the store doesn't write it in this process. A key-value store has no read error: a value is there or not.
    static func kept<T: Decodable>(_ type: T.Type, _ key: String, in defaults: any KeyValueStore, held: inout Set<String>) -> T? {
        if let data = defaults.data(forKey: key) {
            if let value = try? JSONDecoder().decode(type, from: data) { return value }
            let aside = asideKey(key, data)
            if defaults.data(forKey: aside) == nil, defaults.string(forKey: aside) == nil { copy(key) { defaults.set(data, forKey: aside) } }
            if defaults.data(forKey: aside) != data { held.insert(key) }
        } else if let text = defaults.string(forKey: key) {
            let aside = asideKey(key, Data(text.utf8))
            if defaults.data(forKey: aside) == nil, defaults.string(forKey: aside) == nil { copy(key) { defaults.set(text, forKey: aside) } }
            if defaults.string(forKey: aside) != text { held.insert(key) }
        }
        if held.contains(key) { StoreFile.log.error("autocomplete: \(key) not decodable and not set aside; not written this run") }
        return nil
    }

    /// The side key for a value under `key` whose bytes are `bytes`: "autocompleteMetrics.unreadable-<SHA-256 of the
    /// bytes>". Named by what it holds, not by the time, so the same damaged value found at every launch is kept once,
    /// and two different values never share a key: no copy is ever written over by another, and there is one per
    /// distinct damaged value, however many launches find it.
    static func asideKey(_ key: String, _ bytes: Data) -> String {
        "\(key).unreadable-" + SHA256.hash(data: bytes).map { String(format: "%02x", $0) }.joined()
    }

    private static func copy(_ key: String, _ set: () -> Void) {
        set()
        StoreFile.log.error("autocomplete: \(key) not decodable; set aside under its own key, starting empty")
    }
}

/// A key-value store that writes through to `inner`, except to the keys `held` (values the autocomplete store couldn't
/// keep a copy of): those it leaves as they are. What the user loses meanwhile: what autocomplete counts and learns for
/// that key in this process is not saved; the next launch tries again.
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

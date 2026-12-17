import Crypto
import Foundation

extension AutocompleteStore {
    /// The value kept under `key` in `defaults`, if there is one that decodes. Anything else there (bytes that don't
    /// decode: cut off, from a version that kept it otherwise; or a value of another type, a string from a hand edit) is
    /// the user's, and copied first to a key of its own beside it (`asideKey`), never removed, so the store's next write
    /// under `key` loses none of it. A key-value store has no read error: a value is there or not.
    static func kept<T: Decodable>(_ type: T.Type, _ key: String, in defaults: any KeyValueStore) -> T? {
        if let data = defaults.data(forKey: key) {
            if let value = try? JSONDecoder().decode(type, from: data) { return value }
            setAside(key, data, in: defaults) { defaults.set(data, forKey: $0) }
        } else if let text = defaults.string(forKey: key) {
            setAside(key, Data(text.utf8), in: defaults) { defaults.set(text, forKey: $0) }
        }
        return nil
    }

    /// The side key for a value under `key` whose bytes are `bytes`: "autocompleteMetrics.unreadable-<SHA-256 of the
    /// bytes>". Named by what it holds, not by the time, so the same damaged value found at every launch is kept once,
    /// and two different values never share a key: no copy is ever written over by another, and there is one per
    /// distinct damaged value, however many launches find it.
    static func asideKey(_ key: String, _ bytes: Data) -> String {
        "\(key).unreadable-" + SHA256.hash(data: bytes).map { String(format: "%02x", $0) }.joined()
    }

    /// `copy` to `asideKey`, unless a copy is there already (the same bytes: its name says so); logged when it is made.
    private static func setAside(_ key: String, _ bytes: Data, in defaults: any KeyValueStore, copy: (String) -> Void) {
        let aside = asideKey(key, bytes)
        guard defaults.data(forKey: aside) == nil, defaults.string(forKey: aside) == nil else { return }
        copy(aside)
        StoreFile.log.error("autocomplete: \(key) not decodable; set aside under its own key, starting empty")
    }
}

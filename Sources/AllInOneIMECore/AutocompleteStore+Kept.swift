import Foundation

extension AutocompleteStore {
    /// The value kept under `key` in `defaults`, if there is one that decodes. One that doesn't (cut off, from a version
    /// that kept it otherwise) is copied first to a key of its own beside it ("autocompleteMetrics.unreadable-<UTC seconds>"),
    /// never removed, so the store's next write under `key` loses none of the user's bytes. A key-value store has no read
    /// error: a value is there or not.
    static func kept<T: Decodable>(_ type: T.Type, _ key: String, in defaults: any KeyValueStore,
                                   now: Date = Platform.current.clock.now) -> T? {
        guard let data = defaults.data(forKey: key) else { return nil }
        if let value = try? JSONDecoder().decode(type, from: data) { return value }
        let stem = "\(key).unreadable-\(Int(now.timeIntervalSince1970))"
        var aside = stem, attempt = 1
        while defaults.data(forKey: aside) != nil, attempt < 100 {  // never over another set aside (a clock set back)
            attempt += 1
            aside = "\(stem)-\(attempt)"
        }
        defaults.set(data, forKey: aside)
        StoreFile.log.error("autocomplete: \(key) not decodable; set aside under its own key, starting empty")
        return nil
    }
}

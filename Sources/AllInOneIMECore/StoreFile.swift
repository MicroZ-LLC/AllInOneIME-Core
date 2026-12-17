import Foundation

/// How a store finds its file, the four cases told apart: a store that took "can't be read" for "not there" started
/// empty and then wrote that empty store over the user's file (quality review 0.7.9). Used by `LearnedStore` and the
/// iCloud sync's jargon list; a shell reads its own legacy files through it too (`read`).
public enum StoreFile {
    /// A store file as it was found.
    public enum Found<Value> {
        /// No file: a fresh store, which may write one.
        case missing
        /// There, but its bytes could not be read (permissions, an I/O error; maybe for a moment only): never written
        /// over or moved, tried again next time.
        case unreadable
        /// Read, but not what the store keeps (cut off, not JSON): the user's bytes, to be set aside (`setAside`).
        case undecodable
        case value(Value)
    }

    /// The bytes of the file at `url`: missing, unreadable, or its data (never `undecodable`). An empty file is its
    /// (empty) data, not missing. Reads the disk: not on the main thread where a key waits.
    public static func read(_ url: URL) -> Found<Data> {
        do {
            return .value(try Data(contentsOf: url))
        } catch {
            // Asked after the read failed, so a file there that can't be read is never taken for one that isn't there.
            return FileManager.default.fileExists(atPath: url.path) ? .unreadable : .missing
        }
    }

    /// The file at `url` decoded by `decode` (which throws for bytes it doesn't take).
    public static func load<Value>(_ url: URL, _ decode: (Data) throws -> Value) -> Found<Value> {
        switch read(url) {
        case .missing: return .missing
        case .unreadable, .undecodable: return .unreadable
        case let .value(data):
            guard let value = try? decode(data) else { return .undecodable }
            return .value(value)
        }
    }

    /// The file at `url` moved aside in its folder ("learned (unreadable 2026-12-17 101500).json", as the iCloud sync sets
    /// one aside: never over another file), so a store that couldn't decode it starts empty without losing the bytes.
    /// Its new name; nil when it couldn't be moved (the caller then writes nothing over it).
    public static func setAside(_ url: URL, now: Date = Platform.current.clock.now) -> String? {
        try? ICloudSyncFolder(url: url.deletingLastPathComponent()).setAside(url.lastPathComponent, now: now)
    }

    static let log = CoreLog(subsystem: "com.allinoneime.inputmethod.AllInOneIME", category: "ime")
}

extension StoreFile.Found {
    /// Whether a store may write its file after finding it so: not over one it couldn't read.
    var writable: Bool {
        if case .unreadable = self { return false }
        return true
    }

    /// What was found, if it was read and decoded.
    public var value: Value? {
        if case let .value(value) = self { return value }
        return nil
    }
}

import Foundation

public enum StoreFile {
    public enum Found<Value> {
        case missing
        case unreadable
        case undecodable
        case value(Value)
    }

    public static func read(_ url: URL) -> Found<Data> {
        do {
            return .value(try Data(contentsOf: url))
        } catch {
            return isNoSuchFile(error) ? .missing : .unreadable
        }
    }

    static func isNoSuchFile(_ error: Error) -> Bool {
        if let error = error as? CocoaError, error.code == .fileReadNoSuchFile || error.code == .fileNoSuchFile { return true }
        if let error = error as? POSIXError { return error.code == .ENOENT }
        let error = error as NSError
        return error.domain == NSPOSIXErrorDomain && error.code == Int(ENOENT)
    }

    public static func load<Value>(_ url: URL, _ decode: (Data) throws -> Value) -> Found<Value> {
        switch read(url) {
        case .missing: return .missing
        case .unreadable, .undecodable: return .unreadable
        case let .value(data):
            guard let value = try? decode(data) else { return .undecodable }
            return .value(value)
        }
    }

    public static func setAside(_ url: URL, now: Date = Platform.current.clock.now) -> String? {
        try? ICloudSyncFolder(url: url.deletingLastPathComponent()).setAside(url.lastPathComponent, now: now)
    }

    static let log = CoreLog(subsystem: "com.allinoneime.inputmethod.AllInOneIME", category: "ime")
}

extension StoreFile.Found {
    var writable: Bool {
        if case .unreadable = self { return false }
        return true
    }

    public var value: Value? {
        if case let .value(value) = self { return value }
        return nil
    }
}

import Crypto
import Foundation

public struct ICloudSyncFolder: Sendable {
    public let url: URL

    public init(url: URL) { self.url = url }

    public static func iCloudDriveRoot(home: URL = CorePaths.home) -> URL {
        home.appendingPathComponent("Library/Mobile Documents/com~apple~CloudDocs", isDirectory: true)
    }

    public static func iCloudDrive(home: URL = CorePaths.home) -> ICloudSyncFolder {
        ICloudSyncFolder(url: iCloudDriveRoot(home: home).appendingPathComponent(ICloudSync.folderName, isDirectory: true))
    }

    public var isAvailable: Bool {
        let drive = url.deletingLastPathComponent().path
        var isFolder: ObjCBool = false
        return FileManager.default.fileExists(atPath: drive, isDirectory: &isFolder) && isFolder.boolValue
            && FileManager.default.isWritableFile(atPath: drive)
    }

    public var exists: Bool { FileManager.default.fileExists(atPath: url.path) }

    public enum Contents: Equatable, Sendable {
        case missing
        case placeholder
        case data(Data)
    }

    public static func placeholderName(of name: String) -> String { "." + name + ".icloud" }

    public static func name(ofPlaceholder file: String) -> String? {
        guard file.hasPrefix("."), file.hasSuffix(".icloud"), file.count > ".icloud".count + 1 else { return nil }
        return String(file.dropFirst().dropLast(".icloud".count))
    }

    public func read(_ name: String) throws -> Contents {
        let file = url.appendingPathComponent(name)
        let fm = FileManager.default
        guard fm.fileExists(atPath: file.path) else {
            let placeholder = file.deletingLastPathComponent().appendingPathComponent(Self.placeholderName(of: file.lastPathComponent))
            guard fm.fileExists(atPath: placeholder.path) else { return .missing }
            Self.startDownloading(file)
            return .placeholder
        }
        guard Self.isDownloaded(file) else {
            Self.startDownloading(file)
            return .placeholder
        }
        return .data(try Data(contentsOf: file))
    }

    public func write(_ name: String, _ data: Data, private: Bool = false) throws {
        let file = url.appendingPathComponent(name)
        try FileManager.default.createDirectory(at: file.deletingLastPathComponent(), withIntermediateDirectories: true)
        if `private` {
            try QuestionHistory.replace(file, with: data)
        } else {
            try data.write(to: file, options: .atomic)
        }
    }

    public func setAside(_ name: String, now: Date = Platform.current.clock.now) throws -> String {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.dateFormat = "yyyy-MM-dd HHmmss"
        let stem = (name as NSString).deletingPathExtension, ext = (name as NSString).pathExtension
        var aside = ""
        for attempt in 0..<100 {
            let suffix = attempt == 0 ? "" : " \(attempt + 1)"
            aside = "\(stem) (unreadable \(formatter.string(from: now))\(suffix))" + (ext.isEmpty ? "" : "." + ext)
            if !FileManager.default.fileExists(atPath: url.appendingPathComponent(aside).path) { break }
        }
        try FileManager.default.moveItem(at: url.appendingPathComponent(name), to: url.appendingPathComponent(aside))
        return aside
    }

    @discardableResult
    public func downloadAll(in subfolder: String) -> Int {
        let base = url.appendingPathComponent(subfolder)
        guard let walker = FileManager.default.enumerator(at: base, includingPropertiesForKeys: nil) else { return 0 }
        var asked = 0
        for case let file as URL in walker {
            if let real = Self.name(ofPlaceholder: file.lastPathComponent) {
                Self.startDownloading(file.deletingLastPathComponent().appendingPathComponent(real))
                asked += 1
            } else if !Self.isDownloaded(file) {
                Self.startDownloading(file)
                asked += 1
            }
        }
        return asked
    }

    public func placeholders(in subfolder: String) -> [String] {
        let base = url.appendingPathComponent(subfolder)
        guard let walker = FileManager.default.enumerator(at: base, includingPropertiesForKeys: nil) else { return [] }
        return walker.compactMap { ($0 as? URL).flatMap { Self.name(ofPlaceholder: $0.lastPathComponent) } }
    }

    public func remove() throws {
        guard exists else { return }
        try Platform.current.files.trash(url)
    }

    static func isDownloaded(_ file: URL) -> Bool {
        #if canImport(Darwin)
        guard let values = try? file.resourceValues(forKeys: [.isUbiquitousItemKey, .ubiquitousItemDownloadingStatusKey]),
            values.isUbiquitousItem == true, let status = values.ubiquitousItemDownloadingStatus
        else { return true }
        return status == .current
        #else
        return true
        #endif
    }

    static func startDownloading(_ file: URL) {
        #if canImport(Darwin)
        try? FileManager.default.startDownloadingUbiquitousItem(at: file)
        #endif
    }
}

extension ICloudSync {
    public static func machineID(platformUUID uuid: String) -> String {
        SHA256.hash(data: Data(("AllInOneIME sync machine " + uuid).utf8)).prefix(16).map { String(format: "%02x", $0) }.joined()
    }
}

public enum RimeSync {
    static func lines(_ text: String) -> [String] {
        text.split(omittingEmptySubsequences: false, whereSeparator: \.isNewline).map(String.init)
    }

    public static func installation(_ text: String, syncDir folder: String?) -> String {
        var lines = Self.lines(text)
        if lines.last == "" { lines.removeLast() }
        lines.removeAll { $0.hasPrefix("sync_dir:") }
        if let folder {
            let quoted = "\"" + folder.replacingOccurrences(of: "\\", with: "\\\\").replacingOccurrences(of: "\"", with: "\\\"") + "\""
            lines.append("sync_dir: " + quoted)
        }
        return lines.isEmpty ? "" : lines.joined(separator: "\n") + "\n"
    }

    public static func syncDir(in text: String) -> String? {
        guard let line = lines(text).first(where: { $0.hasPrefix("sync_dir:") }) else { return nil }
        var value = line.dropFirst("sync_dir:".count).trimmingCharacters(in: .whitespaces)
        if value.hasPrefix("\""), value.hasSuffix("\""), value.count >= 2 {
            value = String(value.dropFirst().dropLast()).replacingOccurrences(of: "\\\"", with: "\"").replacingOccurrences(
                of: "\\\\", with: "\\")
        }
        return value
    }

    @discardableResult
    public static func removeSyncDir(ifItIs ours: URL, userDataDir: URL) throws -> Bool {
        let file = userDataDir.appendingPathComponent("installation.yaml")
        guard let text = try? String(contentsOf: file, encoding: .utf8), let current = syncDir(in: text),
            URL(fileURLWithPath: current).standardizedFileURL.path == ours.standardizedFileURL.path
        else { return false }
        try Data(installation(text, syncDir: nil).utf8).write(to: file, options: .atomic)
        return true
    }

    @discardableResult
    public static func resetInstallationID(userDataDir: URL) throws -> Bool {
        let file = userDataDir.appendingPathComponent("installation.yaml")
        guard let text = try? String(contentsOf: file, encoding: .utf8) else { return false }
        let lines = Self.lines(text)
        let kept = lines.filter { !$0.hasPrefix("installation_id:") }
        guard kept.count != lines.count else { return false }
        try Data(kept.joined(separator: "\n").utf8).write(to: file, options: .atomic)
        return true
    }

    @discardableResult
    public static func setSyncDir(_ folder: URL?, userDataDir: URL) throws -> Bool {
        let file = userDataDir.appendingPathComponent("installation.yaml")
        let text = (try? String(contentsOf: file, encoding: .utf8)) ?? ""
        guard syncDir(in: text) != folder?.path else { return false }
        if folder == nil, text.isEmpty { return false }
        try FileManager.default.createDirectory(at: userDataDir, withIntermediateDirectories: true)
        try Data(installation(text, syncDir: folder?.path).utf8).write(to: file, options: .atomic)
        return true
    }
}

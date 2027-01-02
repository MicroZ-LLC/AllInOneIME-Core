import Crypto
import Foundation

extension ExtensionSourceManager {
    struct Apart: Sendable {
        let root: URL
        let folder: URL
        fileprivate let original: Original?
    }

    fileprivate struct Original: Equatable, Sendable {
        let commits: [String]
        let files: [String: File]
    }

    fileprivate struct File: Equatable, Sendable {
        let content: String?
        let mode: Int?
    }

    enum ApartError: LocalizedError {
        case changedMeanwhile, notItsOwnClone

        var errorDescription: String? {
            switch self {
            case .changedMeanwhile: return SourceText.changedMeanwhile
            case .notItsOwnClone: return SourceText.notItsOwnClone
            }
        }
    }

    func apart(_ source: ExtensionSource, onlyToLook: Bool = false) async throws -> Apart {
        let folder = ExtensionSources.cloneFolder(for: source.url, root: root)
        let isItsOwn = Self.isFolder(folder) && Self.isFolder(folder.appendingPathComponent(".git"))
        guard isItsOwn else { throw ApartError.notItsOwnClone }
        let scratch = stagingFolder.appendingPathComponent(UUID().uuidString, isDirectory: true)
        let apart = Apart(
            root: scratch, folder: ExtensionSources.cloneFolder(for: source.url, root: scratch),
            original: onlyToLook ? nil : try await original(folder))
        do {
            try FileManager.default.createDirectory(
                at: scratch, withIntermediateDirectories: true, attributes: [.posixPermissions: 0o700])
            if onlyToLook {
                try FileManager.default.createDirectory(at: apart.folder, withIntermediateDirectories: false)
                try Self.copy(folder.appendingPathComponent(".git"), to: apart.folder.appendingPathComponent(".git"), under: ".git/")
            } else {
                try Self.copy(folder, to: apart.folder)
                guard try Self.files(in: apart.folder) == apart.original?.files else { throw ApartError.changedMeanwhile }
            }
        } catch {
            discard(apart)
            throw error
        }
        return apart
    }

    func apartToLook(_ source: ExtensionSource) async throws -> Apart? {
        do { return try await apart(source, onlyToLook: true) } catch ApartError.notItsOwnClone { return nil }
    }

    func install(
        _ apart: Apart, _ status: ExtensionSourceStatus, saving save: (ExtensionSourceStatus) throws -> Void, stuck: () -> Bool
    ) async throws {
        let folder = ExtensionSources.cloneFolder(for: status.url, root: root)
        let index = try Self.index(of: folder)
        guard let before = apart.original, try await original(folder) == before else { throw ApartError.changedMeanwhile }
        let saving = { (status: ExtensionSourceStatus) in
            guard (try? Self.files(in: apart.folder)) == before.files, (try? Self.index(of: apart.folder)) == index,
                !Self.isLocked(apart.folder)
            else { throw ApartError.changedMeanwhile }
            try save(status)
        }
        try install(Clone(folder: apart.folder, status: status, bundles: []), saving: saving) {
            putAside(apart.folder, next: folder)
            if !stuck() { putAside(folder, next: folder) }
        }
    }

    func discard(_ apart: Apart) { discard(Clone(folder: apart.root, status: ExtensionSourceStatus(url: ""), bundles: [])) }

    private static func copy(_ folder: URL, to new: URL, under path: String = "") throws {
        let manager = FileManager.default
        try manager.createDirectory(at: new, withIntermediateDirectories: false)
        for name in try manager.contentsOfDirectory(atPath: folder.path) where path + name != ".git/index.lock" {
            let (item, copied) = (folder.appendingPathComponent(name), new.appendingPathComponent(name))
            switch try kind(of: item) {
            case .typeDirectory: try copy(item, to: copied, under: path + name + "/")
            case .typeSocket: continue
            default: try manager.copyItem(at: item, to: copied)
            }
        }
        if let mode = try manager.attributesOfItem(atPath: folder.path)[.posixPermissions] {
            try manager.setAttributes([.posixPermissions: mode], ofItemAtPath: new.path)
        }
    }

    private static func kind(of item: URL) throws -> FileAttributeType {
        let kind = try FileManager.default.attributesOfItem(atPath: item.path)[.type] as? FileAttributeType
        let isGitsSocket = kind == .typeSocket && item.pathComponents.contains(".git")
        guard let kind, isGitsSocket || [.typeDirectory, .typeRegular, .typeSymbolicLink].contains(kind) else {
            throw CocoaError(.fileReadUnknown, userInfo: [NSFilePathErrorKey: item.path])
        }
        return kind
    }

    func putAside(_ folder: URL, next place: URL) {
        let name = place.lastPathComponent + ".kept-" + UUID().uuidString.prefix(8)
        do {
            try FileManager.default.moveItem(at: folder, to: place.deletingLastPathComponent().appendingPathComponent(name))
        } catch {
            keepsStaged(folder)
        }
    }

    private func keepsStaged(_ folder: URL) {
        let parts = (folder.standardizedFileURL.pathComponents, stagingFolder.standardizedFileURL.pathComponents)
        guard Self.isFolder(folder), parts.0.starts(with: parts.1), parts.0.count > parts.1.count else { return }
        let mark = Self.keepMark(of: stagingFolder.appendingPathComponent(parts.0[parts.1.count]))
        try? FileManager.default.createDirectory(at: mark, withIntermediateDirectories: false)
    }

    private static func keepMark(of staged: URL) -> URL { staged.appendingPathExtension("keep") }

    static func isKept(_ staged: URL) -> Bool {
        staged.pathExtension == "keep" || FileManager.default.fileExists(atPath: keepMark(of: staged).path)
    }

    private static func isFolder(_ url: URL) -> Bool {
        (try? FileManager.default.attributesOfItem(atPath: url.path))?[.type] as? FileAttributeType == .typeDirectory
    }

    static func removeAll(at folder: URL) {
        let manager = FileManager.default
        do { try manager.removeItem(at: folder) } catch {
            for name in manager.enumerator(atPath: folder.path)?.compactMap({ $0 as? String }) ?? [] {
                let item = folder.appendingPathComponent(name)
                if isFolder(item) { try? manager.setAttributes([.posixPermissions: 0o700], ofItemAtPath: item.path) }
            }
            try? manager.removeItem(at: folder)
        }
    }

    private static func lock(of folder: URL) -> URL { folder.appendingPathComponent(".git").appendingPathComponent("index.lock") }

    private static func index(of folder: URL) throws -> String? {
        let index = folder.appendingPathComponent(".git").appendingPathComponent("index")
        return FileManager.default.fileExists(atPath: index.path) ? try content(of: index, .typeRegular) : nil
    }

    private static func isLocked(_ folder: URL) -> Bool { FileManager.default.fileExists(atPath: lock(of: folder).path) }

    private func original(_ folder: URL) async throws -> Original {
        guard !Self.isLocked(folder) else {
            let lock = Self.lock(of: folder).path
            throw ExtensionSourceError.git("Unable to create '\(lock)': File exists. Another git process seems to be running there.")
        }
        var commits: [String] = []
        for question in [["rev-parse", "--verify", "-q", "HEAD"], ["for-each-ref"], ["ls-files", "--stage", "-v"]] {
            commits.append(try await call(ExtensionSources.noHooks + question, in: folder).output)
        }
        return Original(commits: commits, files: try Self.files(in: folder))
    }

    private static func files(in folder: URL, under path: String = "") throws -> [String: File] {
        let manager = FileManager.default
        var files: [String: File] = [:]
        for name in try manager.contentsOfDirectory(atPath: folder.path) {
            let (item, name) = (folder.appendingPathComponent(name), path + name)
            guard ![".git/index", ".git/index.lock"].contains(name) else { continue }
            let kind = try kind(of: item)
            guard kind != .typeSocket else { continue }
            let mode = try manager.attributesOfItem(atPath: item.path)[.posixPermissions] as? NSNumber
            files[name] = File(content: try content(of: item, kind), mode: kind == .typeSymbolicLink ? nil : mode?.intValue)
            guard kind == .typeDirectory else { continue }
            files.merge(try self.files(in: item, under: name + "/")) { _, new in new }
        }
        return files
    }

    private static func content(of item: URL, _ kind: FileAttributeType) throws -> String? {
        switch kind {
        case .typeDirectory: return nil
        case .typeSymbolicLink: return "-> " + (try FileManager.default.destinationOfSymbolicLink(atPath: item.path))
        default:
            let file = try FileHandle(forReadingFrom: item)
            defer { try? file.close() }
            var hash = SHA256()
            while let data = try file.read(upToCount: 1 << 20), !data.isEmpty { hash.update(data: data) }
            return hash.finalize().map { String(format: "%02x", $0) }.joined()
        }
    }
}

import Foundation

extension ExtensionSourceManager {
    struct Apart: Sendable {
        let root: URL
        let folder: URL
        fileprivate let original: Original
    }

    fileprivate struct Original: Equatable, Sendable {
        let commits: [String]
        let files: [String: File]
    }

    fileprivate struct File: Equatable, Sendable {
        let size: Int?
        let changed: Date?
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

    func apart(_ source: ExtensionSource) async throws -> Apart {
        let folder = ExtensionSources.cloneFolder(for: source.url, root: root)
        guard Self.isFolder(folder), Self.isFolder(folder.appendingPathComponent(".git")) else { throw ApartError.notItsOwnClone }
        let scratch = stagingFolder.appendingPathComponent(UUID().uuidString, isDirectory: true)
        let apart = Apart(
            root: scratch, folder: ExtensionSources.cloneFolder(for: source.url, root: scratch), original: try await original(folder))
        do {
            try FileManager.default.createDirectory(at: scratch, withIntermediateDirectories: true)
            try FileManager.default.copyItem(at: folder, to: apart.folder)
        } catch {
            discard(apart)
            throw error
        }
        return apart
    }

    func install(
        _ apart: Apart, _ status: ExtensionSourceStatus, saving save: (ExtensionSourceStatus) throws -> Void, stuck: () -> Bool
    ) async throws {
        let folder = ExtensionSources.cloneFolder(for: status.url, root: root)
        guard try await original(folder) == apart.original else { throw ApartError.changedMeanwhile }
        try install(Clone(folder: apart.folder, status: status, bundles: []), saving: save) {
            Self.putAside(apart.folder, next: folder)
            if !stuck() { Self.putAside(folder, next: folder) }
        }
    }

    func discard(_ apart: Apart) { discard(Clone(folder: apart.root, status: ExtensionSourceStatus(url: ""), bundles: [])) }

    private static func putAside(_ folder: URL, next place: URL) {
        let name = place.lastPathComponent + ".kept-" + UUID().uuidString.prefix(8)
        try? FileManager.default.moveItem(at: folder, to: place.deletingLastPathComponent().appendingPathComponent(name))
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

    private func original(_ folder: URL) async throws -> Original {
        var commits: [String] = []
        for question in [["rev-parse", "--verify", "-q", "HEAD"], ["for-each-ref"], ["ls-files", "--stage"]] {
            commits.append(try await call(ExtensionSources.noHooks + question, in: folder).output)
        }
        return Original(commits: commits, files: Self.files(in: folder))
    }

    private static func files(in folder: URL) -> [String: File] {
        let manager = FileManager.default, names = manager.enumerator(atPath: folder.path)
        var files: [String: File] = [:]
        while let name = names?.nextObject() as? String {
            guard name != ".git" else {
                names?.skipDescendants()
                continue
            }
            let attributes = try? manager.attributesOfItem(atPath: folder.appendingPathComponent(name).path)
            let isFolder = attributes?[.type] as? FileAttributeType == .typeDirectory
            files[name] = File(
                size: isFolder ? nil : (attributes?[.size] as? NSNumber)?.intValue,
                changed: isFolder ? nil : attributes?[.modificationDate] as? Date)
        }
        return files
    }
}

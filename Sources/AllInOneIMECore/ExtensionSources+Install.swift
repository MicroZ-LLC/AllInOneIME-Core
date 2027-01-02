import Foundation

extension ExtensionSourceManager {
    private static let swapping = NSLock()

    static func recoverInterruptedSwaps(in root: URL) {
        guard swapping.try() else { return }
        defer { swapping.unlock() }
        Platform.current.files.recoverInterruptedSwaps(in: root)
    }

    func install(
        _ staged: Clone, trashesOld: Bool = false, saving save: (ExtensionSourceStatus) throws -> Void, stuck: () -> Void
    ) throws {
        let (files, place) = (Platform.current.files, ExtensionSources.cloneFolder(for: staged.status.url, root: root))
        let replaces = try Self.swapping.withLock {
            files.recoverInterruptedSwaps(in: root)
            let replaces = FileManager.default.fileExists(atPath: place.path)
            try files.swap(staged.folder, into: place, exists: replaces)
            if replaces { try bringBack(staged.folder, from: place, files, stuck: stuck) }
            return replaces
        }
        do { try save(staged.status) } catch {
            let (new, old) = replaces ? (staged.folder, place) : (place, staged.folder)
            do { try Self.swapping.withLock { try files.swap(new, into: old, exists: replaces) } } catch { stuck() }
            throw error
        }
        if replaces, trashesOld {
            do { try trashItem(staged.folder) } catch { putAside(staged.folder, next: place) }
        }
        discard(staged)
    }

    private func bringBack(_ old: URL, from place: URL, _ files: any FileOps, stuck: () -> Void) throws {
        let manager = FileManager.default
        guard (try? manager.attributesOfItem(atPath: old.path)) == nil else { return }
        for name in try manager.contentsOfDirectory(atPath: root.path) where SystemFileOps.swappedName(name) == place.lastPathComponent {
            if (try? manager.moveItem(at: root.appendingPathComponent(name), to: old)) != nil { return }
        }
        do { try manager.moveItem(at: place, to: old) } catch { stuck() }
        files.recoverInterruptedSwaps(in: root)
        throw FileInUseError(path: place.path, code: 0)
    }

    func isAncestor(_ commit: String, of descendant: String, in folder: URL) async throws -> Bool {
        let result = try await git.run(
            ExtensionSources.noHooks + ["merge-base", "--is-ancestor", commit, descendant], in: folder)
        guard [0, 1].contains(result.status) else { throw ExtensionSourceError.git(ExtensionSources.gitMessage(result)) }
        return result.status == 0
    }

    func fetchWhole(for ref: String, in folder: URL) async throws {
        let known = try await git.run(ExtensionSources.noHooks + ["rev-parse", "--verify", "-q", ref + "^{commit}"], in: folder)
        guard known.status != 0 else { return }
        let shallow = try await call(ExtensionSources.noHooks + ["rev-parse", "--is-shallow-repository"], in: folder)
            .output.contains("true")
        let fetch = ["fetch"] + (shallow ? ["--unshallow"] : []) + ["--no-tags", "--no-recurse-submodules", "--end-of-options", "origin"]
        try await call(ExtensionSources.noHooks + fetch, in: folder)
    }
}

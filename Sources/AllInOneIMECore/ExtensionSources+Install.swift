import Foundation

extension ExtensionSourceManager {
    func install(
        _ staged: Clone, trashesOld: Bool = false, saving save: (ExtensionSourceStatus) throws -> Void, stuck: () -> Void
    ) throws {
        let (files, place) = (Platform.current.files, ExtensionSources.cloneFolder(for: staged.status.url, root: root))
        files.recoverInterruptedSwaps(in: root)
        let replaces = FileManager.default.fileExists(atPath: place.path)
        try files.swap(staged.folder, into: place, exists: replaces)
        do { try save(staged.status) } catch {
            let (new, old) = replaces ? (staged.folder, place) : (place, staged.folder)
            do { try files.swap(new, into: old, exists: replaces) } catch { stuck() }
            throw error
        }
        if replaces, trashesOld {
            do { try trashItem(staged.folder) } catch { putAside(staged.folder, next: place) }
        }
        discard(staged)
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

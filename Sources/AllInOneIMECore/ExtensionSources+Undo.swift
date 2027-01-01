import Foundation

extension ExtensionSourceManager {
    func install(_ staged: Clone, saving save: (ExtensionSourceStatus) throws -> Void) throws {
        let (files, place) = (Platform.current.files, ExtensionSources.cloneFolder(for: staged.status.url, root: root))
        files.recoverInterruptedSwaps(in: root)
        let replaces = FileManager.default.fileExists(atPath: place.path)
        try files.swap(staged.folder, into: place, exists: replaces)
        do { try save(staged.status) } catch {
            try? files.swap(replaces ? staged.folder : place, into: replaces ? place : staged.folder, exists: replaces)
            throw error
        }
        discard(staged)
    }

    func goesBack(to status: ExtensionSourceStatus) async throws {
        guard let commit = status.commit else { return }
        let folder = ExtensionSources.cloneFolder(for: status.url, root: root)
        let head = try await git.run(ExtensionSources.noHooks + ["rev-parse", "--verify", "-q", "HEAD"], in: folder)
        guard head.status == 0, head.output.trimmingCharacters(in: .whitespacesAndNewlines) != commit else { return }
        let result = try await git.run(
            ExtensionSources.noHooks + ["reset", "-q", "--hard", "--end-of-options", commit], in: folder)
        guard result.status == 0 else { throw ExtensionSourceError.git(result.errors) }
    }
}

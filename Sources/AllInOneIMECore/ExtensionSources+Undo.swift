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

    func goesBack(to status: ExtensionSourceStatus) async throws -> ExtensionSourceStatus {
        guard let commit = status.commit else { return status }
        let folder = ExtensionSources.cloneFolder(for: status.url, root: root)
        let result = try await git.run(
            ExtensionSources.noHooks + ["checkout", "-q", "--detach", "--end-of-options", commit], in: folder)
        guard result.status == 0 else { throw ExtensionSourceError.git(result.errors) }
        return status
    }
}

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

    func head(of source: ExtensionSource) async throws -> String {
        try await run(["rev-parse", "--verify", "-q", "HEAD"], on: source).trimmingCharacters(in: .whitespacesAndNewlines)
    }

    func goesBack(to head: String, _ source: ExtensionSource) async throws {
        guard try await self.head(of: source) != head else { return }
        _ = try await run(["reset", "-q", "--hard", "--end-of-options", head], on: source)
    }

    private func run(_ arguments: [String], on source: ExtensionSource) async throws -> String {
        let folder = ExtensionSources.cloneFolder(for: source.url, root: root)
        let result = try await git.run(ExtensionSources.noHooks + arguments, in: folder)
        guard result.status == 0 else { throw ExtensionSourceError.git(ExtensionSources.gitMessage(result)) }
        return result.output
    }
}

import Foundation

extension ExtensionSourceManager {
    func install(_ staged: Clone, saving save: (ExtensionSourceStatus) throws -> Void, stuck: () -> Void) throws {
        let (files, place) = (Platform.current.files, ExtensionSources.cloneFolder(for: staged.status.url, root: root))
        files.recoverInterruptedSwaps(in: root)
        let replaces = FileManager.default.fileExists(atPath: place.path)
        try files.swap(staged.folder, into: place, exists: replaces)
        do { try save(staged.status) } catch {
            let (new, old) = replaces ? (staged.folder, place) : (place, staged.folder)
            do { try files.swap(new, into: old, exists: replaces) } catch { stuck() }
            throw error
        }
        discard(staged)
    }

    func fetchWhole(for ref: String, in folder: URL) async throws {
        let known = try await git.run(ExtensionSources.noHooks + ["rev-parse", "--verify", "-q", ref + "^{commit}"], in: folder)
        guard known.status != 0 else { return }
        let shallow = try await call(ExtensionSources.noHooks + ["rev-parse", "--is-shallow-repository"], in: folder)
            .output.contains("true")
        let fetch = ["fetch"] + (shallow ? ["--unshallow"] : []) + ["--no-tags", "--end-of-options", "origin"]
        try await call(ExtensionSources.noHooks + fetch, in: folder)
    }

    struct Checkout: Equatable {
        let head: String
        let changes: String
    }

    func checkout(of source: ExtensionSource) async throws -> Checkout {
        let head = try await run(["rev-parse", "--verify", "-q", "HEAD"], on: source).trimmingCharacters(in: .whitespacesAndNewlines)
        return Checkout(head: head, changes: try await run(["status", "--porcelain", "--untracked-files=no"], on: source))
    }

    func goesBack(to checkout: Checkout, _ source: ExtensionSource) async throws {
        guard try await self.checkout(of: source) != checkout else { return }
        try await move(["reset", "-q", "--hard"], to: checkout.head, in: ExtensionSources.cloneFolder(for: source.url, root: root))
    }

    private func run(_ arguments: [String], on source: ExtensionSource) async throws -> String {
        let folder = ExtensionSources.cloneFolder(for: source.url, root: root)
        let result = try await git.run(ExtensionSources.noHooks + arguments, in: folder)
        guard result.status == 0 else { throw ExtensionSourceError.git(ExtensionSources.gitMessage(result)) }
        return result.output
    }
}

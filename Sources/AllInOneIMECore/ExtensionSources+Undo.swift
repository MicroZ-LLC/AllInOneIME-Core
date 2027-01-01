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
        let untracked: Set<String>
        var edits = ""
    }

    func checkout(in folder: URL) async throws -> Checkout {
        var now = try await state(of: folder)
        if !now.changes.isEmpty { now.edits = try await run(["stash", "create"], in: folder) }
        return now
    }

    func goesBack(to checkout: Checkout, _ source: ExtensionSource) async throws {
        let folder = ExtensionSources.cloneFolder(for: source.url, root: root)
        guard try await !isStill(checkout, folder) else { return }
        try await move(["reset", "-q", "--hard"], to: checkout.head, in: folder)
        for name in try await untracked(in: folder).subtracting(checkout.untracked) {
            try FileManager.default.removeItem(at: folder.appendingPathComponent(name))
        }
        if !checkout.edits.isEmpty { _ = try await run(["stash", "apply", "-q", "--index", checkout.edits], in: folder) }
    }

    func setAside(_ source: ExtensionSource) {
        let folder = ExtensionSources.cloneFolder(for: source.url, root: root)
        let aside = root.appendingPathComponent(folder.lastPathComponent + ".unsure-" + UUID().uuidString.prefix(8))
        try? FileManager.default.moveItem(at: folder, to: aside)
    }

    private func state(of folder: URL) async throws -> Checkout {
        let head = try await run(["rev-parse", "--verify", "-q", "HEAD"], in: folder)
        let changes = try await run(["status", "--porcelain", "--untracked-files=no"], in: folder)
        return Checkout(head: head, changes: changes, untracked: try await untracked(in: folder))
    }

    private func untracked(in folder: URL) async throws -> Set<String> {
        Set(try await run(["ls-files", "-z", "--others", "--exclude-standard"], in: folder).split(separator: "\0").map(String.init))
    }

    private func isStill(_ checkout: Checkout, _ folder: URL) async throws -> Bool {
        let now = try await state(of: folder)
        guard now.head == checkout.head, now.changes == checkout.changes, now.untracked.isSubset(of: checkout.untracked) else {
            return false
        }
        guard !checkout.edits.isEmpty else { return true }
        return try await git.run(ExtensionSources.noHooks + ["diff", "--quiet", checkout.edits], in: folder).status == 0
    }

    private static let own = ["-c", "user.name=AllInOneIME", "-c", "user.email=extensions@localhost"]

    private func run(_ arguments: [String], in folder: URL) async throws -> String {
        try await call(ExtensionSources.noHooks + Self.own + arguments, in: folder).output.trimmingCharacters(in: .newlines)
    }
}

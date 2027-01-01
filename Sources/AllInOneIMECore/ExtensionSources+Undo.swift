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
        var edits = ""
    }

    func checkout(of source: ExtensionSource) async throws -> Checkout {
        var now = try await state(of: source)
        if !now.changes.isEmpty { now.edits = try await run(["stash", "create"], on: source) }
        return now
    }

    func goesBack(to checkout: Checkout, _ source: ExtensionSource) async throws {
        guard try await !isStill(checkout, source) else { return }
        let folder = ExtensionSources.cloneFolder(for: source.url, root: root)
        try await move(["reset", "-q", "--hard"], to: checkout.head, in: folder)
        if !checkout.edits.isEmpty { _ = try await run(["stash", "apply", "-q", checkout.edits], on: source) }
    }

    func setAside(_ source: ExtensionSource) {
        let folder = ExtensionSources.cloneFolder(for: source.url, root: root)
        let aside = root.appendingPathComponent(folder.lastPathComponent + ".unsure-" + UUID().uuidString.prefix(8))
        try? FileManager.default.moveItem(at: folder, to: aside)
    }

    private func state(of source: ExtensionSource) async throws -> Checkout {
        let head = try await run(["rev-parse", "--verify", "-q", "HEAD"], on: source)
        return Checkout(head: head, changes: try await run(["status", "--porcelain", "--untracked-files=no"], on: source))
    }

    private func isStill(_ checkout: Checkout, _ source: ExtensionSource) async throws -> Bool {
        let now = try await state(of: source)
        guard now.head == checkout.head, now.changes == checkout.changes else { return false }
        guard !checkout.edits.isEmpty else { return true }
        let folder = ExtensionSources.cloneFolder(for: source.url, root: root)
        return try await git.run(ExtensionSources.noHooks + ["diff", "--quiet", checkout.edits], in: folder).status == 0
    }

    private static let own = ["-c", "user.name=AllInOneIME", "-c", "user.email=extensions@localhost"]

    private func run(_ arguments: [String], on source: ExtensionSource) async throws -> String {
        let folder = ExtensionSources.cloneFolder(for: source.url, root: root)
        let result = try await git.run(ExtensionSources.noHooks + Self.own + arguments, in: folder)
        guard result.status == 0 else { throw ExtensionSourceError.git(ExtensionSources.gitMessage(result)) }
        return result.output.trimmingCharacters(in: .newlines)
    }
}

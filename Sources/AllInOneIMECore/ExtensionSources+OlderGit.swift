import Foundation

extension ExtensionSourceManager {
    func checkout(_ ref: String, in folder: URL) async throws {
        try await checkRef(ref)
        do {
            try await call(ExtensionSources.fetchArguments(ref, depth: 1), in: folder)
            try await move(["checkout", "-q", "--detach"], to: "FETCH_HEAD^{commit}", in: folder)
        } catch let error as ExtensionSourceError where ref.count >= 7 && ref.allSatisfy(\.isHexDigit) {
            guard case .git = error else { throw error }
            try await fetchWhole(for: ref, in: folder)
            try await move(["checkout", "-q", "--detach"], to: ref + "^{commit}", in: folder)
        }
    }

    func move(_ arguments: [String], to commit: String, in folder: URL) async throws {
        let command = ExtensionSources.noHooks + arguments, endOfOptions = "--end-of-options"
        if let beforeMoving { beforeMoving(try await checkout(in: folder)) }
        do { try await call(command + [endOfOptions, commit], in: folder) } catch let ExtensionSourceError.git(message)
            where message.contains(endOfOptions) && !commit.hasPrefix("-")
        {
            try await call(command + [commit], in: folder)
        }
    }
}

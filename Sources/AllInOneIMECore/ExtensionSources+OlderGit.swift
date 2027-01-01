import Foundation

extension ExtensionSourceManager {
    func move(_ arguments: [String], to commit: String, in folder: URL) async throws {
        let command = ExtensionSources.noHooks + arguments, endOfOptions = "--end-of-options"
        do { try await call(command + [endOfOptions, commit], in: folder) } catch let ExtensionSourceError.git(message)
            where message.contains(endOfOptions) && !commit.hasPrefix("-")
        {
            try await call(command + [commit], in: folder)
        }
    }
}

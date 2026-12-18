import Foundation

extension AIConfig {
    /// `writing` with the config and the one read before as the file holds them (`encoded`), into a file that exists
    /// (also the iCloud sync's, `ICloudSync.writeConfig`). "Remember recent questions" written: told to a switch-off of it
    /// going on, once written (`QuestionsSwitchOff.configSaved`).
    static func writing(_ values: [String: JSONValue], from before: [String: JSONValue], keys: Set<String>, at url: URL,
                        readFrom source: SystemFileOps.LinkTarget? = nil) throws {
        guard !keys.isEmpty else { return }
        try patchingFile(at: url, readFrom: source) { file in
            let written = keys.union(keys.flatMap { companions[$0] ?? [] })
            // The marks of the commands awaiting confirmation, as the writer changed them, once the commands are written
            // (`following`).
            for key in written where key != ICloudSync.marksKey {
                file[key] = merged(file: file[key], old: before[key], new: values[key], key: key)
            }
            following(&file, written: written, from: before, values: values)
        }
        guard keys.contains("rememberQuestions") else { return }
        QuestionsSwitchOff.configSaved(url, remember: values["rememberQuestions"] != .bool(false))
    }
}

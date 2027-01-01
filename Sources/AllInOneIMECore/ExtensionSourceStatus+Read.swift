import Foundation

extension ExtensionSourceStatus {
    public static func load(from file: URL) -> [String: ExtensionSourceStatus] { (try? read(from: file)) ?? [:] }

    static func read(from file: URL) throws -> [String: ExtensionSourceStatus] {
        let data: Data
        do { data = try Data(contentsOf: file) } catch {
            guard FileManager.default.fileExists(atPath: file.path) else { return [:] }
            throw error
        }
        guard let object = try? OutsideJSON.object(with: data) as? [String: Any] else {
            let formatter = DateFormatter()
            formatter.locale = Locale(identifier: "en_US_POSIX")
            formatter.dateFormat = "yyyyMMdd-HHmmss"
            let aside = file.deletingLastPathComponent()
                .appendingPathComponent(file.lastPathComponent + ".bad-" + formatter.string(from: Platform.current.clock.now))
            try? FileManager.default.moveItem(at: file, to: aside)
            return [:]
        }
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        var statuses: [String: ExtensionSourceStatus] = [:]
        for (url, entry) in object {
            guard JSONSerialization.isValidJSONObject(entry), let entryData = try? JSONSerialization.data(withJSONObject: entry),
                let status = try? decoder.decode(ExtensionSourceStatus.self, from: entryData)
            else { continue }
            statuses[url] = status
        }
        return statuses
    }
}

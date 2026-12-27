import Foundation

enum RecordedSize {
    static func of(_ file: URL) -> Int64? {
        ((try? FileManager.default.attributesOfItem(atPath: file.path))?[.size] as? NSNumber)?.int64Value
    }

    static func matches(_ file: URL) -> Bool {
        let real = file.resolvingSymlinksInPath()
        let record = real.deletingLastPathComponent().appendingPathComponent("install.json")
        guard let data = try? Data(contentsOf: record),
            let recorded = (try? JSONDecoder().decode(LanguagePackRecord.self, from: data))?.size
        else { return false }
        return of(real) == recorded
    }
}

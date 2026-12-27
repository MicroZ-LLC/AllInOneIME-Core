import Foundation

extension RimeService {
    struct LunarCopy: Codable, Equatable {
        static let database = "lunar.db"
        static let recordSuffix = ".allinoneime.json"

        struct Stamp: Codable, Equatable {
            var size: UInt64
            var modified: Double

            init?(_ url: URL, type: FileAttributeType) {
                guard let attributes = try? FileManager.default.attributesOfItem(atPath: url.path),
                    attributes[.type] as? FileAttributeType == type,
                    let size = (attributes[.size] as? NSNumber)?.uint64Value,
                    let modified = attributes[.modificationDate] as? Date
                else { return nil }
                self.size = size
                self.modified = modified.timeIntervalSince1970
            }
        }

        var source: Stamp
        var copy: Stamp
    }
}

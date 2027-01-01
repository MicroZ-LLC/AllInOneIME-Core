import Foundation

extension Data {
    static func ifThere(at url: URL) throws -> Data? {
        do { return try Data(contentsOf: url) } catch let error as CocoaError
            where [.fileReadNoSuchFile, .fileNoSuchFile].contains(error.code)
        {
            return nil
        }
    }
}

extension Config {
    static func orNew(from url: URL) throws -> Config { try Data.ifThere(at: url) == nil ? .default : load(from: url) }
}

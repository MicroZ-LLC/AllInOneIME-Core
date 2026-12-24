import Foundation

extension Config {
    public static func load(from url: URL = defaultURL) throws -> Config {
        let data: Data
        do {
            data = try Data(contentsOf: url)
        } catch CocoaError.fileReadNoSuchFile {
            return .fresh
        }
        return try decoded(data, from: url)
    }

    static func decoded(_ data: Data, from url: URL) throws -> Config {
        do {
            return try OutsideJSON.decode(Config.self, from: data)
        } catch {
            throw ConfigError.malformed(path: url.path, detail: String(describing: error))
        }
    }

    typealias Read = (config: Config, file: SystemFileOps.LinkTarget?)

    static func loadFollowingLinks(_ url: URL) throws -> Read {
        var file = SystemFileOps.LinkTarget(try SystemFileOps.linkedFile(url) ?? url)
        let data: Data
        do {
            data = try file.read()
        } catch CocoaError.fileReadNoSuchFile {
            return (.fresh, file)
        }
        return (try decoded(data, from: url), file)
    }
}

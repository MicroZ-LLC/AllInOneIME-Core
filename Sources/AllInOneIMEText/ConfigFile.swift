import Foundation

public enum ConfigFile {
    public static var userURL: URL {
        #if os(iOS) || os(tvOS) || os(watchOS) || os(visionOS)
        URL(fileURLWithPath: NSHomeDirectory(), isDirectory: true).appendingPathComponent(".config/allinoneime/config.json")
        #else
        FileManager.default.homeDirectoryForCurrentUser
            .appendingPathComponent(".config/allinoneime/config.json")
        #endif
    }

    public static func uiLanguage(from url: URL = userURL) -> String? {
        guard let data = try? Data(contentsOf: url),
            let json = try? OutsideJSON.object(with: data) as? [String: Any],
            let value = json["uiLanguage"] as? String, !value.isEmpty
        else { return nil }
        return value
    }
}

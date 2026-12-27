import Foundation

enum CoreResources {
    static let bundleName = "AllInOneIME-Core_AllInOneIMECore"

    private final class Marker {}

    static func url(forResource name: String, withExtension ext: String) -> URL? {
        url(forResource: name, withExtension: ext, in: places(main: .main, loaded: Bundle(for: Marker.self)))
    }

    static func places(main: Bundle, loaded: Bundle) -> [URL] {
        [
            main.resourceURL, loaded.resourceURL, main.bundleURL, loaded.bundleURL,
            loaded.bundleURL.deletingLastPathComponent(),
        ].compactMap { $0 }
    }

    static func url(forResource name: String, withExtension ext: String, in places: [URL]) -> URL? {
        for place in places {
            for kind in ["bundle", "resources"] {
                let bundle = Bundle(url: place.appendingPathComponent("\(bundleName).\(kind)", isDirectory: true))
                if let url = bundle?.url(forResource: name, withExtension: ext) { return url }
            }
        }
        return nil
    }
}

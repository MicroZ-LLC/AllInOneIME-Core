import AllInOneIMETestSupport
import Foundation
import Testing
@testable import AllInOneIMECore

struct CoreResourcesTests {
    @Test func theLibrarysFolderIsLookedIn() throws {
        let root = TestScratch.temporary("core-resources-\(UUID().uuidString)", isDirectory: true)
        let host = root.appendingPathComponent("host", isDirectory: true)
        let library = root.appendingPathComponent("library", isDirectory: true)
        let contents = library.appendingPathComponent("Contents", isDirectory: true)
        try FileManager.default.createDirectory(at: contents.appendingPathComponent("Resources"),
                                                withIntermediateDirectories: true)
        try Data(Self.infoPlist.utf8).write(to: contents.appendingPathComponent("Info.plist"))
        let besideLibrary = try Self.bundle(in: library, kind: "resources", word: "library")
        try FileManager.default.createDirectory(at: host, withIntermediateDirectories: true)
        let main = try #require(Bundle(url: host))
        let loaded = try #require(Bundle(url: library))

        let places = CoreResources.places(main: main, loaded: loaded)
        #expect(places.contains(loaded.bundleURL))
        #expect(places.contains(loaded.bundleURL.deletingLastPathComponent()))
        let found = try #require(CoreResources.url(forResource: "Words", withExtension: "txt", in: places))
        #expect(try String(contentsOf: found, encoding: .utf8) == "library\n", "\(found.path), not \(besideLibrary.path)")
        #expect(CoreResources.url(forResource: "Words", withExtension: "txt", in: [host]) == nil)
        #expect(CoreResources.url(forResource: "Other", withExtension: "txt", in: places) == nil)

        _ = try Self.bundle(in: host, kind: "bundle", word: "host")
        let first = try #require(CoreResources.url(forResource: "Words", withExtension: "txt", in: places))
        #expect(try String(contentsOf: first, encoding: .utf8) == "host\n")
    }

    static let infoPlist = """
        <?xml version="1.0" encoding="UTF-8"?>
        <!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
        <plist version="1.0"><dict><key>CFBundleIdentifier</key><string>com.example.library</string></dict></plist>
        """

    static func bundle(in folder: URL, kind: String, word: String) throws -> URL {
        let bundle = folder.appendingPathComponent("\(CoreResources.bundleName).\(kind)", isDirectory: true)
        try FileManager.default.createDirectory(at: bundle, withIntermediateDirectories: true)
        try Data("\(word)\n".utf8).write(to: bundle.appendingPathComponent("Words.txt"))
        return bundle
    }
}

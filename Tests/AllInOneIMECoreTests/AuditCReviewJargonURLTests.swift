import AllInOneIMETestSupport
import Foundation
import Testing
@testable import AllInOneIMECore

struct AuditCReviewJargonURLTests {
    @Test func theJargonURLIsMadeWithoutAskingTheFileSystem() throws {
        let folder = TestScratch.temporary("auditc-review-jargon-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: folder) }
        var config = Config.default
        config.jargonFile = folder.path
        let url = config.jargonURL
        #expect(!url.hasDirectoryPath, "\(url.absoluteString): made after asking the file system whether \(folder.path) is a folder")
        #expect(url.standardizedFileURL.path == folder.standardizedFileURL.path, "\(url.path)")
    }
}

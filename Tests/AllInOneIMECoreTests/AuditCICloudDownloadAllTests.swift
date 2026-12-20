import AllInOneIMETestSupport
import Foundation
import Testing
@testable import AllInOneIMECore

struct AuditCICloudDownloadAllTests {
    let root = TestScratch.temporary("auditc-icloud-\(UUID().uuidString)")
    var folder: ICloudSyncFolder { ICloudSyncFolder(url: root.appendingPathComponent("AllInOneIME")) }

    @Test func zeroAskedMeansEveryFileUnderTheFolderIsLocal() throws {
        defer { try? FileManager.default.removeItem(at: root) }
        let folder = self.folder
        #expect(folder.downloadAll(in: "rime") == 0)
        try folder.write("rime/this-mac/rime_ice.userdb.txt", Data("# Rime user dictionary\n".utf8))
        try folder.write("rime/other-mac/rime_ice.userdb.txt", Data("# Rime user dictionary\n".utf8))
        try folder.write("rime/other-mac/installation.yaml", Data("installation_id: other-mac\n".utf8))
        try folder.write("rime/.DS_Store", Data())
        try folder.write("settings.json", Data("{}".utf8))
        #expect(folder.placeholders(in: "rime").isEmpty)
        #expect(folder.downloadAll(in: "rime") == 0)

        try folder.write("rime/third-mac/.rime_ice.userdb.txt.icloud", Data())
        #expect(folder.downloadAll(in: "rime") > 0)
        try FileManager.default.removeItem(at: folder.url.appendingPathComponent("rime/third-mac/.rime_ice.userdb.txt.icloud"))
        try folder.write("rime/third-mac/rime_ice.userdb.txt", Data("# Rime user dictionary\n".utf8))
        #expect(folder.downloadAll(in: "rime") == 0)
    }
}

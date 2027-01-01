import Foundation
import Testing

@testable import AllInOneIMECore

struct SpeechModelTests {
    private func model(_ files: [SpeechModel.File], in folder: URL) -> SpeechModel {
        SpeechModel(folder: folder, files: files, source: "http://127.0.0.1:9/", allowsLocalHTTP: true)
    }

    private func inFolder(_ body: (URL) async throws -> Void) async throws {
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent("speech-\(UUID().uuidString)")
        defer { try? FileManager.default.removeItem(at: folder) }
        try await body(folder)
    }

    @Test func isInstalledOnlyWithEveryFileWhole() async throws {
        try await inFolder { folder in
            let files = [SpeechModel.File(name: "a", bytes: 3, sha256: ""), SpeechModel.File(name: "b", bytes: 2, sha256: "")]
            let model = self.model(files, in: folder)
            #expect(!model.isInstalled)
            try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
            try Data([1, 2, 3]).write(to: folder.appendingPathComponent("a"))
            try Data([1]).write(to: folder.appendingPathComponent("b"))
            #expect(!model.isInstalled)
            try Data([1, 2]).write(to: folder.appendingPathComponent("b"))
            #expect(model.isInstalled)
            try model.remove()
            #expect(!model.isInstalled && !FileManager.default.fileExists(atPath: folder.path))
            try model.remove()
        }
    }

    @Test func aDownloadThatFailsLeavesNoModel() async throws {
        try await inFolder { folder in
            let model = self.model([SpeechModel.File(name: "a", bytes: 3, sha256: "00")], in: folder)
            await #expect(throws: LanguagePackError.self) { try await model.download { _ in } }
            #expect(!model.isInstalled)
            let left = try FileManager.default.contentsOfDirectory(atPath: folder.path)
            #expect(left.isEmpty)
        }
    }

    @Test func theEngineIsDownloadedFromItsOwnPlaceAndRunsOnlyUnchanged() async throws {
        let program = "#!/bin/sh"
        let server = try LocalServer { request in
            request.hasPrefix("GET /engine/run ") ? [.send(LocalServer.header(bodyLength: program.utf8.count) + program)] : []
        }
        defer { server.stop() }
        try await inFolder { folder in
            let engine = SpeechModel.File(name: "run", bytes: Int64(program.utf8.count), sha256: PluginLibrary.sha256(Data(program.utf8)),
                                          source: server.url.deletingLastPathComponent().absoluteString + "engine/", runs: true)
            let model = self.model([engine], in: folder)
            #expect(throws: (any Error).self) { try model.checkedEngine() }
            try await model.download { _ in }
            let place = try model.checkedEngine()
            #expect(model.isInstalled && FileManager.default.isExecutableFile(atPath: place.path))
            try Data("#!/bin/no".utf8).write(to: place)
            #expect(throws: LanguagePackError.self) { try model.checkedEngine() }
        }
    }

    @Test func theShippedFilesArePinned() {
        let model = SpeechModel()
        #expect(model.files.allSatisfy { $0.sha256.count == 64 && $0.bytes > 0 })
        #expect(model.source.hasPrefix("https://") && model.source.contains(SpeechModel.revision))
        #expect(model.files.filter(\.runs).count == 1 && model.files.allSatisfy { $0.source?.hasPrefix("https://") ?? true })
    }
}

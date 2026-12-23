import Foundation
import Testing
@testable import AllInOneIMECore
import AllInOneIMETestSupport

extension ICloudSyncQuestionsRaceTests {
    @Test func aQuestionWriteTheRoundGaveUpOnEndsBeforeTheFolderGoes() throws {
        let busy = DispatchSemaphore(value: 0), started = DispatchSemaphore(value: 0)
        QuestionHistory.fileQueue.async {
            started.signal()
            _ = busy.wait(timeout: .now() + FakeHost.patience)
        }
        defer { busy.signal() }
        #expect(started.wait(timeout: .now() + FakeHost.patience) == .success, "the file's queue never ran the block keeping it busy")
        let rig = try SyncRig()
        let mac = try rig.mac("A") { $0.iCloudSync = ICloudSyncSettings(enabled: true, recentQuestions: true) }
        let cloud = rig.folder.url.appendingPathComponent(ICloudSync.questionsFile)
        try FileManager.default.createDirectory(at: rig.folder.url, withIntermediateDirectories: true)
        let outcome = Self.round(0, engine: mac.engine, cloud: cloud, deadline: 1, arriving: FakeHost.patience)
        #expect(outcome.problems.contains { $0.contains("the question was not written within") }, "\(outcome.problems)")
        DispatchQueue.global().asyncAfter(deadline: .now() + 0.5) { busy.signal() }
        let running = Self.ended(outcome)
        #expect(running.isEmpty, "still running after \(FakeHost.patience) s: \(running)")
        try FileManager.default.removeItem(at: rig.root)
        QuestionHistory.fileQueue.sync {}
        let remade = FileManager.default.fileExists(atPath: rig.root.path)
        #expect(!remade, "the question's write ran after the rig's folder went, and made it again: \(rig.root.path)")
    }
}

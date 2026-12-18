import Foundation
import Testing
@testable import AllInOneIMECore

/// A question's write the round gave up on (`written` timed out) is still queued: it runs once the file's queue or lock
/// lets it, and its `update` makes the questions file's folder again (`QuestionHistory.writeHeld`). The round hands it
/// back as it hands back the merges it gave up on, so that `ended` waits for it too, before the rig's folder goes:
/// otherwise it runs after the folder was removed and makes it again, or writes into it while it is removed (review of
/// #23, ICloudSyncQuestionsRaceTests.swift:32). Part of the race tests' suite (an extension): run one at a time with
/// them, as they share the file's queue and lock.
extension ICloudSyncQuestionsRaceTests {
    /// The file's queue busy (as on a loaded machine) past the round's deadline, so the round's first question is not
    /// written in time and the round ends. The queue goes on a moment later, while the round's caller waits for what the
    /// round gave up on (`ended`), as `aQuestionAskedWhileTheSyncMergesIsKept` does before its rig goes; then the rig's
    /// folder goes. Nothing the round started may still run then: the folder stays gone.
    @Test func aQuestionWriteTheRoundGaveUpOnEndsBeforeTheFolderGoes() throws {
        let busy = DispatchSemaphore(value: 0), started = DispatchSemaphore(value: 0)
        QuestionHistory.fileQueue.async {
            started.signal()
            _ = busy.wait(timeout: .now() + 10)
        }
        defer { busy.signal() }  // on every way out (a second signal is harmless)
        #expect(started.wait(timeout: .now() + 10) == .success, "the file's queue never ran the block keeping it busy")
        let rig = try SyncRig()
        let mac = try rig.mac("A") { $0.iCloudSync = ICloudSyncSettings(enabled: true, recentQuestions: true) }
        let cloud = rig.folder.url.appendingPathComponent(ICloudSync.questionsFile)
        try FileManager.default.createDirectory(at: rig.folder.url, withIntermediateDirectories: true)
        let outcome = Self.round(0, engine: mac.engine, cloud: cloud, deadline: 1)
        #expect(outcome.problems.contains { $0.contains("the question was not written within") }, "\(outcome.problems)")
        DispatchQueue.global().asyncAfter(deadline: .now() + 0.5) { busy.signal() }  // the queue goes on
        let running = Self.ended(outcome)
        #expect(running.isEmpty, "still running after 10 s: \(running)")
        try FileManager.default.removeItem(at: rig.root)  // what the rig does as it goes (`SyncRig.deinit`)
        QuestionHistory.fileQueue.sync {}  // whatever the round left queued has run
        let remade = FileManager.default.fileExists(atPath: rig.root.path)
        #expect(!remade, "the question's write ran after the rig's folder went, and made it again: \(rig.root.path)")
    }
}

import AllInOneIMETestSupport
import Foundation
import Testing
@testable import AllInOneIMECore

@Suite(.serialized)
struct Quality079QuestionsSetAsideKeepsSyncingAcceptanceTests {
    typealias Place = Quality079StoresAcceptanceTests.Place

    static let on = ICloudSyncSettings(enabled: true, recentQuestions: true)
    static let cutOff = Data("{ \"entries\": [ cut off".utf8)

    static func texts(of report: ICloudSyncEngine.Report) -> [String] {
        Mirror(reflecting: report).children.filter { $0.label != "outcome" }.flatMap { strings(in: $0.value) }
    }

    static func strings(in value: Any) -> [String] {
        if let text = value as? String { return [text] }
        return Mirror(reflecting: value).children.flatMap { strings(in: $0.value) }
    }

    static func icloudQuestions(_ mac: ProbeMac) -> [String]? {
        guard case let .data(data)? = try? mac.engine.folder.read(ICloudSync.questionsFile),
              let read = ICloudSyncEngine.decodedQuestions(data) else { return nil }
        return read.history.entries.map(\.question)
    }

    @Test(.enabled(if: Quality079Permissions.hold, "this process writes a 555 folder (root): the case can't be made"))
    func aFailedSetAsideMoveLetsTheOtherCategoriesUploadAndTheQuestionsWait() throws {
        let world = ProbeWorld()
        let a = ProbeMac("q079-r18-keeps", in: world, drive: world.drive("q079-r18-keeps")) {
            $0.iCloudSync = Self.on
            $0.customCommands = [probeCommand("alpha")]
        }
        let data = a.dir.appendingPathComponent("AllInOneIME", isDirectory: true)
        try FileManager.default.createDirectory(at: data.appendingPathComponent("iCloudSync"), withIntermediateDirectories: true)
        defer { Place.allowAll(in: data) }
        a.engine.questionsURL = data.appendingPathComponent("recent-questions.json")
        a.engine.stateURL = data.appendingPathComponent("iCloudSync/state.json")
        a.ask("Quokka from A", at: pt(1))
        let first = a.sync(at: pt(2))
        try #require(first.outcome == .synced && Self.icloudQuestions(a) == ["Quokka from A"],
                     "the premise: A synced its question (\(first.outcome), iCloud has \(Self.icloudQuestions(a) ?? []))")
        let icloudBefore = try? a.engine.folder.read(ICloudSync.questionsFile)

        a.edit(at: pt(2.5)) { $0.maxTokens = 3210; $0.customCommands.append(probeCommand("beta")) }
        let url = a.engine.questionsURL
        try Self.cutOff.write(to: url)
        try FileManager.default.setAttributes([.posixPermissions: 0o555], ofItemAtPath: data.path)
        try #require(!FileManager.default.isWritableFile(atPath: data.path), "setup: the 555 folder is writable")
        try #require(FileManager.default.isReadableFile(atPath: url.path), "setup: the questions file can't be read")
        var moveError: String?
        do {
            _ = try ICloudSyncFolder(url: data).setAside(url.lastPathComponent, now: pt(3))
        } catch {
            moveError = ICloudSyncEngine.describe(error)
        }
        let expected = try #require(moveError, "setup: the test's own set-aside moved the file in the 555 folder")
        try #require((try? Data(contentsOf: url)) == Self.cutOff, "setup: the test's move touched the file")

        let report = a.sync(at: pt(3))
        try #require((try? Data(contentsOf: url)) == Self.cutOff && report.questionsSetAside == nil,
                     "the premise: the move failed, the bad file is where it was (set aside: \(report.questionsSetAside ?? "nothing"))")
        #expect(report.outcome == .waiting && report.waitingFor.contains(.recentQuestions),
                "the run says \(report.outcome), waiting for \(report.waitingFor): not the recent questions alone waiting")
        #expect(report.uploaded.contains("maxTokens") && report.uploaded.contains(ICloudSync.commandsKey),
                "the other categories' changes didn't go up: uploaded \(report.uploaded)")
        #expect(Self.texts(of: report).contains { $0.contains(expected) },
                "the move's error \"\(expected)\" isn't in the run's report (outcome aside): \(Self.texts(of: report))")
        #expect((try? a.engine.folder.read(ICloudSync.questionsFile)) == icloudBefore,
                "iCloud's questions.json changed in a run that merged no questions")
        let b = ProbeMac("q079-r18-keeps-B", in: world, drive: world.path("q079-r18-keeps")) { $0.iCloudSync = Self.on }
        b.sync(at: pt(3.5))
        #expect(b.config.maxTokens == 3210 && b.commands == ["alpha", "beta"],
                "B didn't get A's changes: maxTokens \(b.config.maxTokens), commands \(b.commands)")

        Place.allowAll(in: data)
        let retry = a.sync(at: pt(4))
        #expect(retry.questionsSetAside != nil && !FileManager.default.fileExists(atPath: url.path),
                "the run after the folder became writable didn't set the bad file aside (\(retry.outcome), \(retry.questionsSetAside ?? "nothing"))")
        #expect(retry.outcome == .synced && !retry.waitingFor.contains(.recentQuestions),
                "the run after the folder became writable says \(retry.outcome), waiting for \(retry.waitingFor)")
        #expect(!Self.texts(of: retry).contains { $0.contains(expected) }, "the earlier move's error is still reported: \(Self.texts(of: retry))")
        let aside = data.appendingPathComponent(retry.questionsSetAside ?? "-")
        #expect((try? Data(contentsOf: aside)) == Self.cutOff, "the bad file's bytes aren't under the name set aside")
        a.ask("Wombat from A", at: pt(5))
        let after = a.sync(at: pt(6))
        #expect(after.outcome == .synced && (Self.icloudQuestions(a) ?? []).contains("Wombat from A"),
                "a question asked after the retry didn't reach iCloud (\(after.outcome)): \(Self.icloudQuestions(a) ?? [])")
        withExtendedLifetime(world) {}
    }
}

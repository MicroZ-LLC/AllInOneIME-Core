import AllInOneIMETestSupport
import Foundation
import Testing
@testable import AllInOneIMECore

@Suite(.serialized)
struct Quality079Round3UploadAcceptanceTests {
    enum Action: String, CaseIterable, Sendable, CustomTestStringConvertible {
        case clear, rememberOff
        var testDescription: String { rawValue }
    }

    enum Window: String, CaseIterable, Sendable, CustomTestStringConvertible {
        case uploadOnly
        case afterTheLocalWrite
        var testDescription: String { rawValue }
    }

    static let questionsOn = ICloudSyncSettings(enabled: true, recentQuestions: true)

    static func icloudQuestions(_ drive: URL, sourceLocation: SourceLocation = #_sourceLocation) throws -> [String] {
        let url = drive.appendingPathComponent("AllInOneIME").appendingPathComponent(ICloudSync.questionsFile)
        let data = try #require(try? Data(contentsOf: url), "iCloud's questions.json is gone", sourceLocation: sourceLocation)
        let read = try #require(ICloudSyncEngine.decodedQuestions(data), "iCloud's questions.json can't be read",
                                sourceLocation: sourceLocation)
        return read.history.entries.map(\.question)
    }

    @Test(arguments: Action.allCases, Window.allCases)
    func nothingTheUserRemovedIsUploadedByARunGoingOn(_ action: Action, _ window: Window) throws {
        let world = ProbeWorld()
        let drive = world.drive("quality079-r3-\(action)-\(window)")
        let a = ProbeMac("q079-r3A", in: world, drive: drive) { $0.iCloudSync = Self.questionsOn }
        let b = ProbeMac("q079-r3B", in: world, drive: drive) { $0.iCloudSync = Self.questionsOn }
        a.ask("Shared one", at: pt(1))
        a.sync(at: pt(2)); b.sync(at: pt(3))
        if window == .afterTheLocalWrite {
            b.ask("Asked on B", at: pt(4))
            b.sync(at: pt(5))
        }
        a.ask("Private on A", at: pt(6))
        let before = Set(try a.questions + Self.icloudQuestions(drive))
        let icloudBefore = Set(try Self.icloudQuestions(drive))
        let bHad = Set(b.questions)
        #expect(!icloudBefore.contains("Private on A"), "setup")

        let url = a.engine.questionsURL
        var engine = a.engine
        engine.now = { pt(7) }
        var localWrites = 0
        let hook = Quality079Round2SyncAcceptanceTests.Hook()
        engine.beforeQuestionsCommit = { commit in
            if commit == .local { localWrites += 1 }
            guard commit == .upload, !hook.called else { return }
            hook.called = true
            do {
                switch action {
                case .clear:
                    try QuestionHistory.update(at: url) { $0 = QuestionHistory() }
                    try QuestionHistory.update(at: url) {
                        $0.record(.init(question: "Asked after the Clear", answer: "a new answer", date: pt(7.5)))
                    }
                case .rememberOff:
                    try Quality079Round2SyncAcceptanceTests.turnRememberOff(a, at: pt(7))
                }
            } catch { hook.problem = error }
        }
        let report = engine.run()
        try #require(hook.called, "setup: the run had nothing to upload (\(report.outcome))")
        try #require(hook.problem == nil, "setup: \(String(describing: hook.problem))")
        #expect(localWrites == (window == .afterTheLocalWrite ? 1 : 0), "setup: the window (\(localWrites) local writes)")

        let uploaded = Set(try Self.icloudQuestions(drive)).subtracting(icloudBefore).intersection(before)
        #expect(uploaded.isEmpty, "removed by the user during the run, but uploaded: \(uploaded.sorted()) (\(report.outcome))")
        switch action {
        case .rememberOff:
            #expect(a.questions.isEmpty, "Remember off, but this Mac's file has \(a.questions)")
            a.edit(at: pt(9)) { $0.rememberQuestions = true }
            a.sync(at: pt(9)); b.sync(at: pt(10)); a.sync(at: pt(11)); b.sync(at: pt(12))
            #expect(Set(b.questions).isSuperset(of: bHad), "B lost questions to Remember turned off on A: \(b.questions)")
            #expect(!b.questions.contains("Private on A") && !a.questions.contains("Private on A"),
                    "A's private question went up: A \(a.questions), B \(b.questions)")
        case .clear:
            #expect(a.questions == ["Asked after the Clear"], "after the Clear this Mac's file has \(a.questions)")
            let next = a.sync(at: pt(8))
            b.sync(at: pt(9)); a.sync(at: pt(10))
            let cloud = try Self.icloudQuestions(drive)
            #expect(cloud.contains("Asked after the Clear"),
                    "the question asked after the Clear didn't reach iCloud on the next run (\(next.outcome)): \(cloud)")
            #expect(a.questions == ["Asked after the Clear"], "after the next runs this Mac's file has \(a.questions)")
            #expect(Set(b.questions).isDisjoint(with: before), "the Clear didn't reach B: \(b.questions)")
            #expect(Set(cloud).isDisjoint(with: before), "cleared questions in iCloud: \(cloud)")
        }
    }
}

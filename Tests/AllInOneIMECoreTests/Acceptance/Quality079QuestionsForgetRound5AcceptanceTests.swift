import AllInOneIMETestSupport
import Foundation
import Testing
@testable import AllInOneIMECore

@Suite(.serialized)
struct Quality079QuestionsForgetRound5AcceptanceTests {
    typealias R1 = Quality079QuestionsForgetAcceptanceTests
    typealias R3 = Quality079QuestionsForgetRound3AcceptanceTests

    enum Look: String, CaseIterable, Sendable, CustomTestStringConvertible {
        case runWithRememberOff
        case commitOfARunGoingOn
        case nothing
        var testDescription: String { rawValue }
    }

    @Test(arguments: Look.allCases)
    func anEmptyFileDoesNotEndTheSwitchOffBeforeItsOwnClear(_ look: Look) throws {
        let world = ProbeWorld()
        let drive = world.drive("q079-r5-empty-\(look)")
        let a = ProbeMac("q079-r5A", in: world, drive: drive) { $0.iCloudSync = R1.questionsOn }
        let b = ProbeMac("q079-r5B", in: world, drive: drive) { $0.iCloudSync = R1.questionsOn }
        a.sync(at: pt(1))
        b.ask("Asked on B", at: pt(2)); b.ask("Also on B", at: pt(2.5))
        b.sync(at: pt(3))
        let onB: Set<String> = ["Asked on B", "Also on B"]
        let url = a.engine.questionsURL
        try #require(a.questions.isEmpty && Set(R1.icloudQuestions(drive)) == onB,
                     "setup: A \(a.questions), iCloud \(R1.icloudQuestions(drive))")

        a.engine.forgetQuestionsSeen()
        let beforeOwnClear = R3.QueueGate()
        defer {
            beforeOwnClear.open()
            QuestionHistory.fileQueue.sync {}
            withExtendedLifetime(world) {}
        }
        QuestionHistory.updateLater(at: url) { $0 = QuestionHistory() }
        try #require(beforeOwnClear.waitReached(), "setup: the questions' file queue never came to the switch-off's mark")

        var seen = "no look"
        switch look {
        case .runWithRememberOff:
            R1.save(a, false, at: pt(4))
            let (report, commits) = R3.run(a, at: pt(4.5))
            seen = "a run with Remember off (commits tried: \(commits), \(report.outcome))"
        case .commitOfARunGoingOn:
            var engine = a.engine
            engine.now = { pt(4.5) }
            var commits: [ICloudSyncEngine.QuestionsCommit] = []
            engine.beforeQuestionsCommit = { commit in
                if commits.isEmpty { R1.save(a, false, at: pt(4)) }
                commits.append(commit)
            }
            let report = engine.run()
            try #require(!commits.isEmpty, "setup: A's run came to no commit (\(report.outcome))")
            seen = "a run going on, Remember saved off at its first commit (commits tried: \(commits), \(report.outcome))"
        case .nothing:
            R1.save(a, false, at: pt(4))
        }
        try #require(!a.config.rememberQuestions, "setup: Remember isn't saved off")

        R1.save(a, true, at: pt(5))
        let fileBefore = R3.data(url), icloudBefore = R1.icloudData(drive)
        let first = R3.run(a, at: pt(6)), second = R3.run(a, at: pt(7))
        let fileAfter = R3.data(url), icloudAfter = R1.icloudData(drive)
        let runs = "runs: \(first.commits) \(first.report.outcome); \(second.commits) \(second.report.outcome)"
        #expect(fileAfter == fileBefore,
                "after \(seen): A's runs wrote A's questions file before the switch-off's own clear: \(R3.questions(fileAfter)) (\(runs))")
        #expect(icloudAfter == icloudBefore,
                "after \(seen): A's runs changed iCloud's questions before the switch-off's own clear: \(R3.questions(icloudAfter)) (\(runs))")

        beforeOwnClear.open()
        QuestionHistory.fileQueue.sync {}
        a.sync(at: pt(8)); b.sync(at: pt(9)); a.sync(at: pt(10)); b.sync(at: pt(11))
        let icloud = R1.icloudData(drive).flatMap(ICloudSyncEngine.decodedQuestions)
        #expect(icloud?.cleared == nil,
                "after \(seen): A's switch-off went up as a Clear dated \(String(describing: icloud?.cleared)): iCloud has \(R1.icloudQuestions(drive))")
        #expect(onB.isSubset(of: Set(b.questions)), "after \(seen): B lost its questions to A's switch-off: \(b.questions)")
        #expect(onB.isSubset(of: Set(a.questions)), "after \(seen): Remember on again, B's questions didn't come back to A: \(a.questions)")
        #expect(a.state.questionsCleared == nil,
                "after \(seen): A's record took the switch-off for a Clear: \(String(describing: a.state.questionsCleared))")
    }

    enum Failed: String, CaseIterable, Sendable, CustomTestStringConvertible {
        case afterTheClear
        case beforeTheClear
        var testDescription: String { rawValue }
    }

    @Test(arguments: Failed.allCases)
    func aSwitchOffWhoseSaveFailedEndsOnceItsClearHasRun(_ failed: Failed) throws {
        let m = R1.macs("r5-save-\(failed)")
        let url = m.a.engine.questionsURL, configURL = m.a.engine.configURL
        let store = SettingsStore(configURL: configURL)
        try #require(store.config.rememberQuestions && store.loadError == nil, "setup: A's Settings: \(String(describing: store.loadError))")
        store.questionsForgotten = { [engine = m.a.engine] in
            engine.forgetQuestionsSeen()
            QuestionHistory.updateLater(at: engine.questionsURL) { $0 = QuestionHistory() }
        }
        let busy = failed == .beforeTheClear ? R3.QueueGate() : nil
        defer {
            busy?.open()
            QuestionHistory.fileQueue.sync {}
            withExtendedLifetime(m.world) {}
        }
        store.setRememberQuestions(false)
        if failed == .afterTheClear { QuestionHistory.fileQueue.sync {} }
        let original = try Data(contentsOf: configURL)
        try Data("[]".utf8).write(to: configURL)
        store.save()
        try original.write(to: configURL)
        try #require(store.failedSaves == 1 && store.saveError != nil && store.config.rememberQuestions,
                     "setup: the save didn't fail and go back to Remember on (failed saves: \(store.failedSaves))")
        try #require(m.a.config.rememberQuestions, "setup: A's config file says Remember off")
        let icloud = Set(R1.icloudQuestions(m.drive))
        try #require(icloud == ["Asked on B", "Shared one"], "setup: iCloud: \(icloud)")

        if let busy {
            let fileBefore = R3.data(url), icloudBefore = R1.icloudData(m.drive)
            try #require(R3.questions(fileBefore).contains(R1.secret), "setup: A's file before the clear: \(R3.questions(fileBefore))")
            let (report, commits) = R3.run(m.a, at: pt(7))
            #expect(R3.data(url) == fileBefore,
                    "before the clear: A's run wrote A's questions file: \(R3.questions(R3.data(url))) (commits tried: \(commits), \(report.outcome))")
            #expect(R1.icloudData(m.drive) == icloudBefore,
                    "before the clear: A's run changed iCloud's questions: \(R1.icloudQuestions(m.drive)) (commits tried: \(commits), \(report.outcome))")
            busy.open()
            QuestionHistory.fileQueue.sync {}
        }
        try #require(m.a.questions.isEmpty, "setup: A's file after the clear: \(m.a.questions)")

        let (report, commits) = R3.run(m.a, at: pt(8))
        #expect(Set(m.a.questions) == icloud,
                "the save failed, Remember on: A's run after the clear didn't bring iCloud's questions back: A has \(m.a.questions) (commits tried: \(commits), \(report.outcome))")
        m.a.sync(at: pt(9)); m.b.sync(at: pt(10))
        #expect(Set(m.a.questions) == icloud, "A after a second run: \(m.a.questions)")
        #expect(!m.a.questions.contains(R1.secret) && !R1.icloudQuestions(m.drive).contains(R1.secret) && !m.b.questions.contains(R1.secret),
                "A's question from before the switch-off is back: A \(m.a.questions), iCloud \(R1.icloudQuestions(m.drive)), B \(m.b.questions)")
        #expect(R1.icloudData(m.drive).flatMap(ICloudSyncEngine.decodedQuestions)?.cleared == nil, "a Clear went up")
        #expect(icloud.isSubset(of: Set(m.b.questions)), "B lost questions: \(m.b.questions)")
    }

    enum Before: String, CaseIterable, Sendable, CustomTestStringConvertible {
        case offAndOnAgain
        case nothing
        var testDescription: String { rawValue }
    }

    @Test(arguments: Before.allCases)
    func aDeletionAfterTheRestoringRunIsAClear(_ before: Before) throws {
        let m = R1.macs("r5-restore-\(before)")
        let url = m.a.engine.questionsURL
        defer { withExtendedLifetime(m.world) {} }
        if before == .offAndOnAgain {
            R3.offThenOn(m.a, .settled, at: 6.5)
            try #require(m.a.questions.isEmpty && m.a.config.rememberQuestions, "setup: A after off and on: \(m.a.questions)")
        }
        let (report, commits) = R3.run(m.a, at: pt(7))
        let restored = Set(R1.icloudQuestions(m.drive))
        try #require(restored.isSuperset(of: ["Asked on B", "Shared one"]) && Set(m.a.questions) == restored,
                     "setup: A's run didn't bring iCloud's questions into A's file: A \(m.a.questions), iCloud \(restored) (commits tried: \(commits), \(report.outcome))")

        try FileManager.default.removeItem(at: url)
        let (next, nextCommits) = R3.run(m.a, at: pt(8))
        let back = restored.intersection(m.a.questions)
        #expect(back.isEmpty,
                "\(before): questions deleted after the restoring run came back to A: \(back.sorted()) (commits tried: \(nextCommits), \(next.outcome))")
        let icloud = R1.icloudData(m.drive).flatMap(ICloudSyncEngine.decodedQuestions)
        #expect(icloud?.cleared != nil, "\(before): the deletion didn't go up as a Clear: iCloud has \(R1.icloudQuestions(m.drive))")
        m.b.sync(at: pt(9)); m.a.sync(at: pt(10))
        #expect(restored.intersection(m.b.questions).isEmpty, "\(before): B kept the questions A deleted: \(m.b.questions)")
        #expect(restored.intersection(m.a.questions).isEmpty, "\(before): A got the deleted questions back later: \(m.a.questions)")
    }
}

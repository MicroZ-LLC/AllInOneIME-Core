import Foundation
import Testing
@testable import AllInOneIMECore

@Suite(.serialized)
struct Quality079QuestionsSetAsideRaceAcceptanceTests {
    typealias Box<T> = ICloudSyncQuestionsRaceTests.Box<T>

    static let on = ICloudSyncSettings(enabled: true, recentQuestions: true)
    static let cutOff = Data("{ \"entries\": [ cut off".utf8)
    static let asked = "Quokka asked during the sync"

    static func uploaded(_ mac: ProbeMac) -> [String] {
        let url = mac.engine.folder.url.appendingPathComponent(ICloudSync.questionsFile)
        return (try? Data(contentsOf: url)).flatMap(ICloudSyncEngine.decodedQuestions)?.history.entries.map(\.question) ?? []
    }

    static func setAside(_ mac: ProbeMac) -> [(name: String, data: Data)] {
        let stem = mac.engine.questionsURL.deletingPathExtension().lastPathComponent + " (unreadable "
        let names = ((try? FileManager.default.contentsOfDirectory(atPath: mac.dir.path)) ?? []).filter { $0.hasPrefix(stem) }.sorted()
        return names.map { ($0, (try? Data(contentsOf: mac.dir.appendingPathComponent($0))) ?? Data()) }
    }

    @Test func aQuestionSavedBetweenTheRunsReadAndItsSetAsideIsKeptAndSynced() throws {
        let world = ProbeWorld()
        let a = ProbeMac("q079-setaside-race-A", in: world, drive: world.drive("q079-questions-setaside-race")) { $0.iCloudSync = Self.on }
        a.ask("Quokka earlier", at: pt(1))
        a.sync(at: pt(2))
        try #require(Self.uploaded(a) == ["Quokka earlier"], "the premise: A's question is in iCloud (\(Self.uploaded(a)))")
        let url = a.engine.questionsURL
        try Self.cutOff.write(to: url)

        var engine = a.engine
        engine.now = { pt(3) }
        let called = Box(false), inTime = Box(false), atSeam = Box<Data?>(nil), saved = Box<Result<String?, Error>?>(nil)
        let done = DispatchSemaphore(value: 0)
        engine.beforeQuestionsCommit = { _ in
            guard !called.value else { return }
            called.value = true
            atSeam.value = try? Data(contentsOf: url)
            QuestionHistory.updateLater(at: url, { $0.record(.init(question: Self.asked, answer: "an answer", date: pt(3))) }) { result in
                saved.value = result.map { $0.setAside }
                done.signal()
            }
            // swiftlint:disable:next blocking_call
            inTime.value = done.wait(timeout: .now() + 5) == .success
        }
        let report = engine.run()
        try #require(called.value, """
            the run never called `beforeQuestionsCommit` before setting A's file aside (\(report.outcome), set aside: \
            \(report.questionsSetAside ?? "nothing")): no seam reaches the window between its read of the file and its move
            """)
        if !inTime.value {
            // swiftlint:disable:next blocking_call
            _ = done.wait(timeout: .now() + 5)
        }
        try #require(inTime.value, "the question's save waited for the run: the run held the file's lock at its seam")
        try #require(atSeam.value == Self.cutOff, "the run's seam came after it moved A's file: \(atSeam.value.map { "\($0.count) bytes" } ?? "no file")")
        let aside = try #require(try saved.value?.get(), "the premise: the save set the cut-off file aside itself (\(String(describing: saved.value)))")

        let files = Self.setAside(a)
        let holding = files.filter { ICloudSyncEngine.decodedQuestions($0.data) != nil }.map { $0.name }
        #expect(a.questions == [Self.asked], "the question saved during the run is gone from A's recent questions: \(a.questions); set aside: \(holding)")
        #expect(holding.isEmpty, "the run moved aside the file the save wrote: \(holding)")
        #expect(files.map { $0.name } == [aside] && files.map { $0.data } == [Self.cutOff],
                "set aside: \(files.map { $0.name }), expected the cut-off bytes once, as \(aside)")
        #expect(report.questionsSetAside == nil, "the run says it set A's file aside: \(report.questionsSetAside ?? "")")
        #expect(report.waitingFor.contains(.recentQuestions),
                "A's file changed after the run read it: the run waits (\(report.outcome), \(report.waitingFor))")

        let next = a.sync(at: pt(4))
        #expect(next.outcome == .synced, "the next run: \(next.outcome)")
        #expect(Set(Self.uploaded(a)) == [Self.asked, "Quokka earlier"], "iCloud: \(Self.uploaded(a))")
        #expect(Set(a.questions) == [Self.asked, "Quokka earlier"], "A: \(a.questions)")
    }
}

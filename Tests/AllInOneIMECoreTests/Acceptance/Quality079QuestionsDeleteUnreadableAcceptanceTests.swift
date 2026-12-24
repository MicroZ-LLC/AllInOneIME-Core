import AllInOneIMETestSupport
import Foundation
import Testing
@testable import AllInOneIMECore

@Suite(.serialized)
struct Quality079QuestionsDeleteUnreadableAcceptanceTests {
    typealias Place = Quality079StoresAcceptanceTests.Place

    static func unreadableFile(in place: Place) throws -> (url: URL, bytes: Data) {
        let url = place.folder.appendingPathComponent("recent-questions.json")
        var history = QuestionHistory()
        history.record(.init(question: "Quokka asked before Remember was turned off", answer: "an answer", date: pt(1)))
        try history.write(to: url)
        let bytes = try Data(contentsOf: url)
        try FileManager.default.setAttributes([.posixPermissions: 0o000], ofItemAtPath: url.path)
        try #require(!FileManager.default.isReadableFile(atPath: url.path), "setup: the 000 file is readable")
        try #require(FileManager.default.isWritableFile(atPath: place.folder.path), "setup: the folder can't be written")
        return (url, bytes)
    }

    @Test(.enabled(if: Quality079Permissions.hold, "this process reads a 000 file (root): the case can't be made"))
    func deletingEveryQuestionRemovesAFileThatCannotBeRead() throws {
        let place = try Place()
        let (url, _) = try Self.unreadableFile(in: place)

        let outcome = Result { try QuestionHistory().write(to: url) }
        Place.allowAll(in: place.folder)
        #expect(!FileManager.default.fileExists(atPath: url.path),
                "every question deleted (Remember turned off) while the file can't be read, and the file is still there: \(outcome)")
        let back = QuestionHistory.load(from: url).entries.map(\.question)
        #expect(back.isEmpty, "the file readable again (Remember on again): the questions deleted are listed again: \(back)")
        #expect(place.names.isEmpty, "something was left in its place or set aside beside it: \(place.names)")
    }

    @Test(.enabled(if: Quality079Permissions.hold, "this process reads a 000 file (root): the case can't be made"))
    func savingQuestionsOverAFileThatCannotBeReadStillLeavesIt() throws {
        let place = try Place()
        let (url, bytes) = try Self.unreadableFile(in: place)
        var newer = QuestionHistory()
        newer.record(.init(question: "Quokka asked while the file can't be read", answer: "an answer", date: pt(2)))

        let outcome = Result { try newer.write(to: url) }
        Place.allowAll(in: place.folder)
        #expect((try? Data(contentsOf: url)) == bytes, "the unreadable questions file was written over or moved (\(outcome); \(place.names))")
        #expect(place.names == [url.lastPathComponent], "something was set aside or marked beside it: \(place.names)")
    }
}

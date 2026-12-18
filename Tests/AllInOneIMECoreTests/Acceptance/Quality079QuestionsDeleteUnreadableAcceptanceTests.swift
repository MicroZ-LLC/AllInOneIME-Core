import AllInOneIMETestSupport
import Foundation
import Testing
@testable import AllInOneIMECore

/// The independent review of PR #18 at fbcd7ad, finding "Turning off Remember can leave old questions on disk"
/// (QuestionHistory.swift:159), written by a separate agent (AGENTS.md rules 11 and 20): the implementer never edits this
/// file; if a test looks wrong, say so in the PR.
///
/// "Remember recent questions" turned off deletes every question kept (`SettingsStore.setRememberQuestions`, whose
/// `questionsForgotten` the Mac app fills: the mark of a deletion without a Clear, then the file deleted; Settings' Clear
/// deletes them the same way). PR #18's guard (`StoreFile.Found.unreadable`: a file there that can't be read now is never
/// written over, moved or removed) stops that deletion too: with the file at permissions 000 in a folder that can be
/// written, `QuestionHistory.update` and `write` throw `UnreadableFile` before anything is deleted. The switch is saved as
/// off, the old questions stay on disk, and once the file can be read again they are listed again (and, with Remember on
/// again, synced).
///
/// What must happen, as the review puts it: deleting every question is a deletion of its own, made under the file's lock
/// (`QuestionHistory.fileLock`), that removes the file without reading it: nothing of it is kept, so there is nothing to
/// read. The core's way to say "no questions" today is `write` of an empty history ("none: the file goes"); the guard
/// stays for what keeps some of the file: a save (`write` of questions) and a change through `update` (one question
/// deleted: `Quality079QuestionsUnreadableAcceptanceTests`). Temporary folders only; every permission is given back before
/// the folder goes.
@Suite(.serialized)
struct Quality079QuestionsDeleteUnreadableAcceptanceTests {
    typealias Place = Quality079StoresAcceptanceTests.Place

    /// A questions file in `place` with one question, then made unreadable (000) in its folder, which can be written. Its
    /// URL and its bytes.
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
        // Fails today: writeHeld (QuestionHistory.swift:129-130) throws UnreadableFile before it gets to the deletion of an
        // empty history (:132-134); update (:158-159) throws before its change is made.
        let place = try Place()
        let (url, _) = try Self.unreadableFile(in: place)

        let outcome = Result { try QuestionHistory().write(to: url) }  // every question deleted: none written
        Place.allowAll(in: place.folder)  // readable again
        #expect(!FileManager.default.fileExists(atPath: url.path),
                "every question deleted (Remember turned off) while the file can't be read, and the file is still there: \(outcome)")
        let back = QuestionHistory.load(from: url).entries.map(\.question)
        #expect(back.isEmpty, "the file readable again (Remember on again): the questions deleted are listed again: \(back)")
        #expect(place.names.isEmpty, "something was left in its place or set aside beside it: \(place.names)")
    }

    /// Must not change (passes today): a save over a file that can't be read leaves it as it is, nothing set aside or
    /// marked beside it. A fix that drops the guard for every `write` fails here.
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

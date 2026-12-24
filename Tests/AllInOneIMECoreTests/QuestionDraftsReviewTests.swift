import Foundation
import Testing
@testable import AllInOneIMECore

struct QuestionDraftsReviewTests {
    private let frontMatter = """
        Two versions:

        ```drafts
        ```yaml
        ---
        title: Hello
        ---
        ```
        ---
        ```yaml
        ---
        title: Hi
        ---
        ```
        ```
        """

    @Test func versionsWithASeparatorLineAreReadAsTheyWereWritten() {
        let round = QuestionChat.Round(question: "front matter?", written: frontMatter)
        #expect(round.answer == "Two versions:")
        #expect(round.versions == ["---\ntitle: Hello\n---", "---\ntitle: Hi\n---"])
    }

    @Test func aSavedRoundsVersionsComeBackTheSame() {
        let saved = [QuestionChat.Round(question: "front matter?", written: frontMatter),
                     QuestionChat.Round(question: "and a third?", answer: "Here:", versions: ["---\ntitle: Hey\n---", "title: Yo"])]
        let (first, turns, latest) = QuestionChat.turns(saved)
        let back = QuestionChat.shown(QuestionChat.rounds(first: first, turns: turns, latest: latest))
        #expect(back == saved, "\(back.map(\.versions))")
        let again = QuestionChat.turns(back)
        #expect(QuestionChat.shown(QuestionChat.rounds(first: again.first, turns: again.turns, latest: again.latest)) == saved)
    }

    @Test func aPlainVersionIsWrittenBackAsBefore() {
        #expect(QuestionChat.Drafts.text("Two:", versions: ["One", "Two"]) == "Two:\n\n```drafts\nOne\n---\nTwo\n```")
    }

    @Test func noVersionShowsAndGoesWhileTheAnswerComesIn() {
        let text = """
            Two versions:

            ```drafts
            First version
            ---
            ```swift
            print("hi")
            ```
            ```
            """
        var seen: [[String]] = []
        for end in text.indices.dropFirst() + [text.endIndex] {
            let complete = end == text.endIndex
            let lines = Converter.lines(String(text[..<end]), drafts: true, complete: complete)
            let versions = QuestionChat.shown([QuestionChat.Round(question: "q", answer: lines)], complete: complete)[0].versions
            if seen.last != versions { seen.append(versions) }
        }
        #expect(seen == [[], ["First version", "print(\"hi\")"]], "\(seen)")
    }
}

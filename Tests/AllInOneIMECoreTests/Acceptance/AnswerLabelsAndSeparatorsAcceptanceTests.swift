import Testing
@testable import AllInOneIMECore

private func read(_ written: String, complete: Bool = true, cutOff: Bool = false) -> QuestionChat.Round {
    let text = complete ? Converter.whole(written, ai: true, stopReason: cutOff ? "max_tokens" : nil) ?? "" : written
    let lines = Converter.lines(text, drafts: true, unfenced: true, complete: complete)
    return AICommand.round(question: "q", written: lines, complete: complete)
}

private func texts(_ round: QuestionChat.Round) -> [String] { round.versions.map { AICommand.labelled($0).text } }

private func labels(_ round: QuestionChat.Round) -> [String] { round.versions.map { AICommand.labelled($0).label } }

private func block(_ body: String) -> String { "```drafts\n" + body + "\n```" }

@Suite struct AnswerLabelDivisionAcceptanceTests {
    static let body = "label: Formal\nDear Ann, the meeting moved.\nlabel: Short\nMeeting moved to Friday.\n\nlabel: Warm\nHi Ann!"
    static let versions = ["Dear Ann, the meeting moved.", "Meeting moved to Friday.", "Hi Ann!"]

    @Test(arguments: [block(body), body, "```drafts\n" + body])
    func labelLinesDivideABlockThatHasNoSeparator(_ written: String) {
        let round = read(written)
        #expect(texts(round) == Self.versions)
        #expect(labels(round) == ["Formal", "Short", "Warm"])
        #expect(round.answer == "")
    }

    @Test func labelLinesDivideOnceTheClosingFenceCame() {
        #expect(texts(read(block(Self.body) + "\n", complete: false)) == Self.versions)
    }

    @Test func aFenceLineThatTurnsOutToOpenCodeFinishesNoRowThatLaterChanges() {
        let written = "```drafts\nlabel: A\nOne.\nlabel: B\nTwo.\n```" + "swift\nlet x = 1\n```\n```"
        let final = texts(read(written))
        var finished: [String] = []
        for end in written.indices {
            let prefix = String(written[..<end])
            let round = read(prefix, complete: false)
            let now = Array(texts(round).dropLast())
            #expect(now.starts(with: finished), "\(prefix.debugDescription): \(now)")
            #expect(final.starts(with: now), "\(prefix.debugDescription): \(now), at last \(final)")
            finished = now
        }
    }

    @Test(arguments: ["```drafts\n" + body, body])
    func labelLinesDoNotDivideWhileTheBlockIsOpen(_ written: String) {
        #expect(read(written, complete: false).versions.count == 1)
    }

    @Test func aLabelLineDirectlyAfterALabelLineStartsNoVersion() {
        let round = read(block("label: A\nlabel: B\nFirst text.\nlabel: C\nSecond text."))
        #expect(round.versions.count == 2)
        #expect(texts(round).last == "Second text.")
        #expect(texts(round).first?.contains("First text.") == true)
    }

    @Test func inABlockWithSeparatorsALabelLineInAVersionIsText() {
        let round = read(block("label: A\nThe form says\nlabel: x\nat the top.\n---\nlabel: B\nTwo."))
        #expect(texts(round) == ["The form says\nlabel: x\nat the top.", "Two."])
    }

    @Test func aBlockWithoutSeparatorsAndLabelsStaysOneVersion() {
        #expect(texts(read(block("One paragraph.\n\nAnother."))) == ["One paragraph.\n\nAnother."])
    }

    @Test(arguments: [
        "```drafts\nlabel: A\nOne.\nlabel: B\nTwo.\nlabel: C\nHalf wri",
        "label: A\nOne.\nlabel: B\nTwo.\nlabel: C\nHalf wri",
    ])
    func aCutOffAnswerKeepsOnlyTheFinishedLabelledVersions(_ written: String) {
        #expect(texts(read(written, cutOff: true)) == ["One.", "Two."])
    }

    @Test(arguments: [
        ("Here are three versions:\nlabel: A\nOne.\nlabel: B\nTwo.", "Here are three versions:", ["One.", "Two."]),
        ("以下是几个版本：\nlabel: A\nOne.", "以下是几个版本：", ["One."]),
        ("Sure.\nlabel: A\nOne.\nlabel: B\nTwo.", "Sure.", ["One.", "Two."]),
        ("Here are two versions:\n\nlabel: A\nOne.\n---\nlabel: B\nTwo.", "Here are two versions:", ["One.", "Two."]),
    ])
    func wordsBeforeTheFirstLabelAreTheAnswerNotAVersion(_ written: String, _ answer: String, _ versions: [String]) {
        let round = read(written)
        #expect(round.answer == answer)
        #expect(texts(round) == versions)
    }

    @Test(arguments: ["```", "```text"])
    func anAnswerInAnotherFenceThatStartsWithALabelIsTheBlock(_ fence: String) {
        let round = read(fence + "\nlabel: A\nOne.\n---\nlabel: B\nTwo.\n```")
        #expect(texts(round) == ["One.", "Two."])
        #expect(labels(round) == ["A", "B"])
    }
}

@Suite struct AnswerLabelFormsAcceptanceTests {
    @Test(arguments: [
        "label: Short", "Label: Short", "LABEL: Short", "label：Short", "label : Short", "**label:** Short", "**Label**: Short",
        "**label: Short**", "1. label: Short", "1) label: Short", "- label: Short", "label 1: Short",
    ])
    func everyFormOfALabelLineIsRead(_ line: String) {
        #expect(AICommand.labelled(line + "\nBody text.") == AICommand.Version(label: "Short", text: "Body text."))
    }

    @Test(arguments: ["label: ", "**label:** ", "label："])
    func aValueTooLongForALabelIsTextWithoutTheMarker(_ marker: String) {
        let value = "Thank you so much for sending the report over today."
        #expect(AICommand.labelled(marker + value + "\nSee you.") == AICommand.Version(label: "", text: value + "\nSee you."))
    }

    @Test(arguments: ["**label:** Only this", "label：Only this"])
    func aLoneLabelLineGivesItsValueWithoutTheMarker(_ line: String) {
        #expect(AICommand.labelled(line) == AICommand.Version(label: "", text: "Only this"))
    }
}

@Suite struct AnswerSeparatorFormsAcceptanceTests {
    static let others = ["***", "___", "———", "–––", "- - -", "* * *", "-----", "_ _ _", "  ****  "]

    @Test(arguments: others)
    func otherMarksDivideACompleteBlockWithoutThreeHyphens(_ mark: String) {
        let body = "One.\n\(mark)\nTwo."
        #expect(texts(read(block(body))) == ["One.", "Two."])
        #expect(texts(read(body)) == ["One.", "Two."])
        #expect(QuestionChat.Drafts.parse(block(body)).versions == ["One.", "Two."])
    }

    @Test(arguments: others)
    func otherMarksDoNotDivideWhileTheBlockIsOpen(_ mark: String) {
        #expect(read("```drafts\nOne.\n\(mark)\nTwo", complete: false).versions.count == 1)
    }

    @Test(arguments: others)
    func besideThreeHyphensOtherMarksAreText(_ mark: String) {
        let first = "One.\n\(mark.trimmingCharacters(in: .whitespaces))\nStill one."
        #expect(texts(read(block(first + "\n---\nTwo."))) == [first, "Two."])
    }

    @Test(arguments: ["***", "———"])
    func inASingleLabelledAnswerAMarkIsPartOfItsText(_ mark: String) {
        let text = "Part one.\n\(mark)\nPart two."
        let round = read(block("label: Natural\n" + text))
        #expect(texts(round) == [text])
        #expect(labels(round) == ["Natural"])
    }

    @Test func withLabelsOnlyAMarkDirectlyBeforeALabelDivides() {
        let round = read(block("label: A\nOne.\n***\nStill one.\n\n***\n\nlabel: B\nTwo."))
        #expect(texts(round) == ["One.\n***\nStill one.", "Two."])
        #expect(labels(round) == ["A", "B"])
    }

    @Test func threeHyphensDivideWhileTheBlockStreams() {
        #expect(texts(read("```drafts\nOne.\n---\nTw", complete: false)) == ["One.", "Tw"])
    }

    @Test func aMarkThatLeavesOneVersionIsText() {
        #expect(texts(read(block("***\nOnly one.\n***"))) == ["***\nOnly one.\n***"])
    }

    @Test func otherMarksMakingMoreVersionsThanTheLimitAreText() {
        let seven = (1...7).map { "Part \($0)." }.joined(separator: "\n***\n")
        #expect(texts(read(block(seven))) == [seven])
        let six = (1...6).map { "Part \($0)." }.joined(separator: "\n***\n")
        #expect(QuestionChat.Drafts.parse(block(six)).versions == [six])
    }

    @Test(arguments: ["---"] + others)
    func noMarkDividesReplies(_ mark: String) {
        let (between, inside) = ("\n\(mark)\n", "A\n\(mark.trimmingCharacters(in: .whitespaces))\nstill A")
        for final in [true, false] {
            #expect(ReplyParser.parse(["A", "B", "C"].joined(separator: between), isFinal: final).isEmpty)
        }
        let tagged = [inside, "B", "C"].map { "<reply>\($0)</reply>" }.joined(separator: between)
        #expect(ReplyParser.parse(tagged, isFinal: true).map(\.text) == [inside, "B", "C"])
    }

    @Test(arguments: [
        ["Above\n***\nbelow"], ["Above\n- - -\nbelow"], ["Above\n___\nbelow", "Two"], ["Above\n-----\nbelow", "Two\n———\nthree"],
        ["label: A\nOne\nlabel: B\nTwo"], ["One\nlabel: x\ny\nlabel: z"],
    ])
    func versionsWrittenWithSeparatorOrLabelLinesAreReadBackAsTheyWere(_ versions: [String]) {
        let written = QuestionChat.Drafts.text("Here:", versions: versions)
        #expect(QuestionChat.Drafts.parse(written) == ("Here:", versions))
        let round = AICommand.round(question: "q", written: written, complete: true)
        #expect(round.versions == versions && round.answer == "Here:", "\(written.debugDescription)")
        #expect(read(written).versions == versions, "\(written.debugDescription)")
    }
}

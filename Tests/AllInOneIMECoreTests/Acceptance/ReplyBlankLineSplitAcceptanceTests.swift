import Testing
@testable import AllInOneIMECore

@Suite struct ReplyBlankLineSplitAcceptanceTests {
    static let real = "这是昨天的记录呀，你是想问哪一部分？\n\n这是昨天那条内容，怎么啦？\n\n看起来是昨天的消息，你想让我帮你看看吗？"
    static let realReplies = ["这是昨天的记录呀，你是想问哪一部分？", "这是昨天那条内容，怎么啦？", "看起来是昨天的消息，你想让我帮你看看吗？"]

    private func texts(_ text: String, _ appClass: AppClass = .chat, isFinal: Bool = true) -> [String] {
        ReplyParser.parse(text, isFinal: isFinal, appClass: appClass).map(\.text)
    }

    @Test func threeBlocksWithoutASeparatorAreThreeCompleteRepliesInAChatApp() {
        let lines = ReplyParser.parse(Self.real, isFinal: true, appClass: .chat)
        #expect(lines.map(\.text) == Self.realReplies)
        #expect(lines.allSatisfy { $0.isComplete })
    }

    @Test(arguments: [AppClass.mail, .other])
    func outsideAChatAppBlankLinesNeverSplit(_ appClass: AppClass) {
        #expect(texts(Self.real, appClass) == [Self.real])
    }

    @Test(arguments: ["Here are three options:", "以下是三种回复："])
    func anOpeningLineBeforeThreeBlocksIsNotAReply(_ opening: String) {
        let text = opening + "\n\n" + Self.real
        #expect(texts(text) == Self.realReplies)
        #expect(texts(text, .mail) == [text])
        #expect(texts(text, .other) == [text])
    }

    @Test(arguments: ["Here are three options.\n\nA\n\nB\n\nC", "Hi Ann,\nthree options:\n\nA\n\nB\n\nC"])
    func fourBlocksStayWholeWhenTheFirstIsNotOneOpeningLine(_ text: String) {
        #expect(texts(text) == [text])
    }

    @Test(arguments: [AppClass.chat, .mail, .other])
    func anOpeningLineBeforeThreeSeparatedRepliesIsDropped(_ appClass: AppClass) {
        #expect(texts("Here are three options:\n---\nA\n---\nB\n---\nC", appClass) == ["A", "B", "C"])
        #expect(texts("以下是三种回复：\n***\nA\n***\nB\n***\nC", appClass) == ["A", "B", "C"])
    }

    @Test(arguments: [AppClass.chat, .mail, .other])
    func threePartsWhoseFirstEndsInAColonStayAsTheyAre(_ appClass: AppClass) {
        #expect(texts("Two things:\n---\nB\n---\nC", appClass) == ["Two things:", "B", "C"])
        if appClass == .chat { #expect(texts("Two things:\n\nB\n\nC") == ["Two things:", "B", "C"]) }
    }

    @Test func theAppClassDefaultsToChat() {
        #expect(ReplyParser.parse(Self.real, isFinal: true).map(\.text) == Self.realReplies)
    }

    @Test(arguments: [
        "A\n\n\n\nB\n\nC",
        "A\n   \nB\n \t \nC",
        "A\r\n\r\nB\r\n  \r\nC",
        "\n\nA\n\nB\n\nC\n\n",
    ])
    func anyRunOfBlankLinesDividesTheBlocks(_ text: String) {
        #expect(texts(text) == ["A", "B", "C"])
    }

    @Test(arguments: [
        "1. Sure\n\n2. OK\n\n3. Fine",
        "Option 1: Sure\n\nOption 2: OK\n\nOption 3: Fine",
    ])
    func labelsAreRemovedFromEachBlock(_ text: String) {
        #expect(texts(text) == ["Sure", "OK", "Fine"])
    }

    @Test func aBlockOfSeveralLinesStaysOneReplyWithItsLineBreaks() {
        #expect(texts("A\nA2\n\nB\n\nC\nC2") == ["A\nA2", "B", "C\nC2"])
    }

    @Test func aMailBodyKeepsItsParagraphsAsOneReply() {
        #expect(texts(Self.real, .mail) == [Self.real])
    }

    @Test(arguments: [AppClass.chat, .mail, .other])
    func withASeparatorBlankLinesNeverSplit(_ appClass: AppClass) {
        #expect(texts("A\n\nB\n---\nC", appClass) == ["A\n\nB", "C"])
        #expect(texts("A\n\nB\n\nC\n---\nD", appClass) == ["A\n\nB\n\nC", "D"])
        #expect(texts("A\n\nB\n\nC\n---", appClass) == ["A\n\nB\n\nC"])
    }

    @Test(arguments: ["A\n\nB", "A\n\nB\n\nC\n\nD", "A\n\nB\n\nC\n\nD\n\nE"])
    func anyOtherNumberOfBlocksStaysOneReply(_ text: String) {
        #expect(texts(text) == [text])
        #expect(texts(text, .other) == [text])
    }

    @Test(arguments: [AppClass.chat, .mail, .other])
    func blankLinesNeverSplitWhileTheAnswerArrives(_ appClass: AppClass) {
        let lines = ReplyParser.parse(Self.real, isFinal: false, appClass: appClass)
        #expect(lines.map(\.text) == [Self.real])
        #expect(lines.allSatisfy { !$0.isComplete })
    }

    @Test(arguments: [("com.tencent.xinwechat", 3), ("com.apple.mail", 1)])
    func theReplyPathGivesRowsByTheAppAtTheEnd(_ app: String, _ rows: Int) async throws {
        let converter = AppleAcceptance.converter(AppleAcceptance.apple(), .answering(Self.real))
        let stream = converter.generate(.reply, input: "<their_message>\n昨天的记录\n</their_message>", app: app)
        guard case let .finished(updates) = await AppleAcceptance.outcome(stream) else {
            Issue.record("the reply did not finish")
            return
        }
        let final = try #require(updates.last)
        #expect(final.isFinal)
        #expect(final.result.versions.map(\.text) == (rows == 3 ? Self.realReplies : [Self.real]))
        #expect(updates.dropLast().allSatisfy { $0.result.versions.count <= 1 })
    }
}

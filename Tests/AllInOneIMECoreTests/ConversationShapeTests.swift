import Testing
@testable import AllInOneIMECore

struct ConversationShapeTests {
    static let chatAbove: [String?] = ["AXScrollArea", "AXGroup", "AXSplitGroup"]
    static let chatPieces = [9, 24, 41, 13, 6]

    @Test func aChatsComposerHasItsMessagesRead() {
        let composer = ConversationShape(role: "AXTextArea", above: Self.chatAbove, pieces: Self.chatPieces)
        #expect(composer.fieldRefusal == nil)
        #expect(composer.refusal == nil)
        for role in ["AXTextField", "AXComboBox"] {
            #expect(ConversationShape(role: role, above: Self.chatAbove, pieces: Self.chatPieces).refusal == nil, "\(role)")
        }
        #expect(ConversationShape(role: "AXGroup", selectsText: true, above: Self.chatAbove, pieces: Self.chatPieces).refusal == nil)
    }

    @Test func aWebPagesComposerHasWhatIsAboveItReadAsBefore() {
        let slack = ConversationShape(role: "AXTextArea", selectsText: true, above: ["AXGroup", "AXGroup", "AXWebArea"], pieces: [30])
        #expect(slack.inPage && slack.refusal == nil)
        #expect(ConversationShape(role: "AXGroup", selectsText: true, above: ["AXWebArea"], pieces: [30]).refusal == nil)
    }

    @Test func aFileListIsNoFieldSoNothingAboveItIsAConversation() {
        let finder = ConversationShape(role: "AXOutline", above: ["AXScrollArea", "AXSplitGroup"], pieces: [12, 9, 30, 17, 25, 8, 21, 14, 25])
        #expect(finder.fieldRefusal == .noTextField)
        #expect(ConversationShape(role: "AXWebArea", selectsText: true, above: ["AXScrollArea", "AXGroup"]).fieldRefusal == .noTextField)
        #expect(finder.refusal == .noTextField)
        for role in ["AXList", "AXTable", "AXGroup", "AXWebArea", "AXButton", "AXStaticText"] {
            #expect(ConversationShape(role: role, above: Self.chatAbove, pieces: Self.chatPieces).fieldRefusal == .noTextField, "\(role)")
        }
        #expect(ConversationShape(role: nil, above: Self.chatAbove, pieces: Self.chatPieces).fieldRefusal == .noTextField)
        #expect(ConversationShape(role: "AXLink", above: ["AXGroup", "AXWebArea"], pieces: [30, 40, 50]).refusal == .noTextField)
    }

    @Test func aSearchFieldIsNoConversation() {
        let search = ConversationShape(role: "AXTextField", subrole: "AXSearchField", above: Self.chatAbove, pieces: Self.chatPieces)
        #expect(search.fieldRefusal == .searchField)
        #expect(search.refusal == .searchField)
        let page = ConversationShape(role: "AXTextField", subrole: "AXSearchField", above: ["AXGroup", "AXWebArea"], pieces: [30, 40])
        #expect(page.refusal == .searchField)
    }

    @Test func aFieldInAnItemOfAListIsNoConversation() {
        let rename = ConversationShape(role: "AXTextField", above: ["AXCell", "AXRow", "AXOutline", "AXScrollArea", "AXSplitGroup"],
                                       pieces: [12, 9, 30, 17])
        #expect(rename.fieldRefusal == .listItem)
        #expect(rename.refusal == .listItem)
        for item in [["AXRow", "AXTable"], ["AXList", "AXScrollArea", "AXBrowser"], ["AXGroup", "AXList", "AXScrollArea"], ["AXCell", "AXGrid"]] {
            #expect(ConversationShape(role: "AXTextField", above: item + ["AXSplitGroup"], pieces: Self.chatPieces).fieldRefusal == .listItem, "\(item)")
        }
        let page = ConversationShape(role: "AXTextArea", above: ["AXGroup", "AXList", "AXGroup", "AXWebArea"], pieces: [30])
        #expect(page.refusal == nil)
    }

    @Test func aToolbarsFieldIsNoConversationAsBefore() {
        let address = ConversationShape(role: "AXTextField", above: ["AXGroup", "AXToolbar"], pieces: [30, 40, 50])
        #expect(address.inToolbar && address.refusal == .toolbar)
        #expect(!ConversationShape(role: "AXTextArea", above: ["AXGroup", "AXToolbar", "AXWebArea"]).inToolbar)
    }

    @Test func outsideAPageWhatWasReadMustLookLikeAConversation() {
        func shape(_ pieces: [Int], fields: Int = 0) -> ConversationShape {
            ConversationShape(role: "AXTextArea", above: Self.chatAbove, pieces: pieces, fields: fields)
        }
        #expect(shape([9, 24, 41]).refusal == nil)
        #expect(shape([]).refusal == .notConversation)
        #expect(shape([22]).refusal == .notConversation)
        #expect(shape([5, 80]).refusal == .notConversation)
        #expect(shape([8, 3, 3], fields: 3).refusal == .notConversation)
        #expect(shape([9, 24, 41, 13], fields: 1).refusal == .notConversation)
        #expect(shape([1, 1, 1, 30]).refusal == .notConversation)
        #expect(shape([2, 2, 3]).refusal == nil, "short messages: 好的, 收到, 明天见")
    }

    @Test func onlyAFieldsOwnPaneIsReadPastNoSplitter() {
        #expect(ConversationShape.endsPane("AXSplitter"))
        #expect(!ConversationShape.endsPane("AXScrollArea") && !ConversationShape.endsPane(nil))
    }
}

import Foundation
import Testing
@testable import AllInOneIMECore
import AllInOneIMETestSupport

private typealias Shape = ConversationShape

private extension FakeHost {
    var language: Language { composer.inputLanguage }
}

private let nativePane: [String?] = ["AXScrollArea", "AXGroup", "AXSplitGroup"]
private let pagePane: [String?] = ["AXGroup", "AXGroup", "AXWebArea"]
private let fiveMessages = [24, 18, 31, 9, 27]
private let listRoles = ["AXRow", "AXCell", "AXTable", "AXOutline", "AXList", "AXBrowser", "AXGrid"]

@Suite("Auto language: the messages above the field, only in a conversation (ConversationShape)")
struct ConversationShapeAcceptanceTests {
    struct Read: Sendable, CustomTestStringConvertible {
        var pieces: [Int]
        var fields = 0
        var used: Bool
        var testDescription: String
    }

    @Test(arguments: ["AXOutline", "AXLink", "AXGroup", nil, "AXList", "AXTable", "AXButton", "AXStaticText"] as [String?])
    func anElementNoTextIsTypedInIsRefusedAsNoTextField(_ role: String?) {
        for above in [nativePane, pagePane] {
            let shape = Shape(role: role, selectsText: false, above: above, pieces: fiveMessages)
            #expect(!shape.isTextField, "\(above)")
            #expect(shape.fieldRefusal?.rawValue == "no text field", "\(above)")
            #expect(shape.refusal?.rawValue == "no text field", "\(above)")
        }
    }

    @Test(arguments: ["AXTextField", "AXTextArea", "AXComboBox"])
    func aTextFieldATextAreaAndAComboBoxAreFields(_ role: String) {
        for selectsText in [false, true] {
            let shape = Shape(role: role, selectsText: selectsText, above: nativePane, pieces: fiveMessages)
            #expect(shape.isTextField, "selectsText: \(selectsText)")
            #expect(shape.fieldRefusal == nil, "selectsText: \(selectsText)")
            #expect(shape.refusal == nil, "selectsText: \(selectsText)")
        }
    }

    @Test(arguments: ["AXGroup", "AXScrollArea", "AXStaticText", "AXLink", nil] as [String?])
    func anyOtherRoleThatTellsASelectedTextRangeIsAField(_ role: String?) {
        let shape = Shape(role: role, selectsText: true, above: nativePane, pieces: fiveMessages)
        #expect(shape.isTextField)
        #expect(shape.fieldRefusal == nil)
        #expect(shape.refusal == nil)
        let without = Shape(role: role, selectsText: false, above: nativePane, pieces: fiveMessages)
        #expect(without.refusal?.rawValue == "no text field", "the same element telling no selected text range")
    }

    @Test func aWebPageItselfIsNeverAFieldEvenWhereItTellsASelectedTextRange() {
        for selectsText in [true, false] {
            for above in [nativePane, ["AXScrollArea", "AXGroup"], [] as [String?]] {
                let page = Shape(role: "AXWebArea", selectsText: selectsText, above: above, pieces: fiveMessages)
                #expect(!page.isTextField, "selectsText: \(selectsText) \(above)")
                #expect(page.fieldRefusal == Shape.Refusal.noTextField, "selectsText: \(selectsText) \(above)")
                #expect(page.refusal == Shape.Refusal.noTextField, "selectsText: \(selectsText) \(above)")
                #expect(page.refusal?.rawValue == "no text field", "selectsText: \(selectsText) \(above)")
            }
        }
    }

    @Test(arguments: ["AXTextField", "AXComboBox", "AXTextArea"])
    func aSearchFieldIsRefusedInAWebPageToo(_ role: String) {
        for above in [nativePane, pagePane, [] as [String?]] {
            let shape = Shape(role: role, subrole: "AXSearchField", above: above, pieces: fiveMessages)
            #expect(shape.isTextField, "a search field is a field (2): \(above)")
            #expect(shape.fieldRefusal != nil, "\(above)")
            #expect(shape.refusal != nil, "\(above)")
            #expect(shape.refusal?.rawValue != "no text field", "\(above)")
        }
    }

    @Test func aFieldInAToolbarOutsideAWebPageIsRefused() {
        for above: [String?] in [["AXToolbar"], ["AXGroup", "AXToolbar"], ["AXGroup", "AXToolbar", "AXGroup"]] {
            for role in ["AXTextField", "AXComboBox"] {
                let shape = Shape(role: role, above: above, pieces: fiveMessages)
                #expect(!shape.inPage, "\(above)")
                #expect(shape.inToolbar, "\(role) \(above)")
                #expect(shape.fieldRefusal != nil, "\(role) \(above)")
                #expect(shape.refusal != nil, "\(role) \(above)")
            }
        }
    }

    @Test func aToolbarInsideAWebPageDoesNotRefuseItsField() {
        let shape = Shape(role: "AXTextArea", selectsText: true, above: ["AXGroup", "AXToolbar", "AXGroup", "AXWebArea"],
                          pieces: [30])
        #expect(shape.inPage)
        #expect(!shape.inToolbar)
        #expect(shape.fieldRefusal == nil)
        #expect(shape.refusal == nil)
    }

    @Test(arguments: listRoles)
    func outsideAWebPageAFieldWithAListsRoleAboveItIsRefused(_ list: String) {
        let aboves: [[String?]] = [[list, "AXScrollArea", "AXSplitGroup"], ["AXGroup", list, "AXScrollArea"],
                                   ["AXGroup", "AXGroup", "AXScrollArea", list]]
        for above in aboves {
            for role in ["AXTextField", "AXTextArea"] {
                let shape = Shape(role: role, selectsText: true, above: above, pieces: fiveMessages)
                #expect(!shape.inPage, "\(above)")
                #expect(shape.fieldRefusal != nil, "\(role) \(above)")
                #expect(shape.refusal != nil, "\(role) \(above)")
                #expect(shape.refusal?.rawValue != "no text field", "\(role) \(above)")
            }
        }
    }

    @Test(arguments: listRoles)
    func inAWebPageAListsRoleAboveTheFieldDoesNotRefuseIt(_ list: String) {
        for above: [String?] in [[list, "AXGroup", "AXWebArea"], ["AXGroup", list, "AXWebArea"]] {
            let shape = Shape(role: "AXTextArea", selectsText: true, above: above, pieces: [12])
            #expect(shape.inPage, "\(above)")
            #expect(shape.fieldRefusal == nil, "\(above)")
            #expect(shape.refusal == nil, "\(above)")
        }
    }

    @Test func aWebPageIsWhereTheOutermostElementAboveIsItsWebArea() {
        #expect(Shape(role: "AXTextArea", above: ["AXWebArea"]).inPage)
        #expect(Shape(role: "AXTextArea", above: pagePane).inPage)
        #expect(!Shape(role: "AXTextArea", above: []).inPage, "nothing above")
        #expect(!Shape(role: "AXTextArea", above: nativePane).inPage, "a native window")
        #expect(!Shape(role: "AXTextArea", above: ["AXWebArea", "AXScrollArea", "AXSplitGroup"]).inPage,
                "a web area above, but not the outermost element")
    }

    static let readOutsideAPage = [
        Read(pieces: [2, 2, 2], used: true, testDescription: "three pieces of two characters"),
        Read(pieces: fiveMessages, used: true, testDescription: "five messages"),
        Read(pieces: [24, 1, 18, 1, 1, 31], used: true, testDescription: "three messages among one-character pieces"),
        Read(pieces: [24, 18], used: false, testDescription: "two pieces"),
        Read(pieces: [24, 18, 1], used: false, testDescription: "two pieces and a one-character one"),
        Read(pieces: [2, 2, 1, 1, 1, 1, 1], used: false, testDescription: "two pieces among many one-character ones"),
        Read(pieces: [1, 1, 1, 1, 1, 1], used: false, testDescription: "one-character pieces only"),
        Read(pieces: [24, 18, 0], used: false, testDescription: "two pieces and an empty one"),
        Read(pieces: [], used: false, testDescription: "nothing read"),
        Read(pieces: [24, 18, 31], fields: 1, used: false, testDescription: "three pieces, a form field among them"),
        Read(pieces: fiveMessages, fields: 2, used: false, testDescription: "five pieces, two form fields among them"),
    ]

    @Test(arguments: readOutsideAPage)
    func outsideAWebPageWhatWasReadIsUsedOnlyInAConversationsShape(_ read: Read) {
        for role in ["AXTextArea", "AXTextField"] {
            let shape = Shape(role: role, selectsText: true, above: nativePane, pieces: read.pieces, fields: read.fields)
            #expect(shape.fieldRefusal == nil, "the field itself passes: \(role)")
            #expect((shape.refusal == nil) == read.used, "\(role): \(String(describing: shape.refusal))")
            if !read.used { #expect(shape.refusal?.rawValue != "no text field", "\(role)") }
        }
    }

    static let readInAPage = [
        Read(pieces: [40], used: true, testDescription: "one piece"),
        Read(pieces: [1], used: true, testDescription: "one one-character piece"),
        Read(pieces: [24, 18], used: true, testDescription: "two pieces"),
        Read(pieces: [1, 1, 1, 1], used: true, testDescription: "one-character pieces only"),
        Read(pieces: [3, 22, 8, 18], fields: 2, used: true, testDescription: "a form's fields passed among them"),
    ]

    @Test(arguments: readInAPage)
    func inAWebPageWhatWasReadIsUsedWhateverItsShape(_ read: Read) {
        for role in ["AXTextArea", "AXTextField", "AXGroup"] {
            let shape = Shape(role: role, selectsText: true, above: pagePane, pieces: read.pieces, fields: read.fields)
            #expect(shape.inPage)
            #expect(shape.fieldRefusal == nil, "\(role)")
            #expect(shape.refusal == nil, "\(role): \(String(describing: shape.refusal))")
        }
    }

    @Test func readingStopsAtASplitter() {
        #expect(Shape.endsPane("AXSplitter"))
    }

    @Test(arguments: ["AXSplitGroup", "AXScrollArea", "AXGroup", "AXWindow", "AXSheet", "AXToolbar", "AXWebArea",
                      "AXList", "AXRow", "AXOutline", "AXTabGroup", "AXLayoutArea", "AXStaticText", "AXTextField", "",
                      nil] as [String?])
    func noOtherRoleEndsThePane(_ role: String?) {
        #expect(!Shape.endsPane(role))
    }

    @Test func finderWithItsFileListFocused() {
        let finder = Shape(role: "AXOutline", above: ["AXScrollArea", "AXSplitGroup"], pieces: [14, 9, 22, 17, 11, 8])
        #expect(!finder.isTextField)
        #expect(finder.fieldRefusal?.rawValue == "no text field")
        #expect(finder.refusal?.rawValue == "no text field")
    }

    @Test func finderRenamingAFile() {
        let rename = Shape(role: "AXTextField", selectsText: true,
                           above: ["AXCell", "AXRow", "AXOutline", "AXScrollArea", "AXSplitGroup"],
                           pieces: [14, 9, 22, 17, 11])
        #expect(rename.isTextField)
        #expect(!rename.inPage)
        #expect(rename.fieldRefusal != nil, "refused before anything is read")
        #expect(rename.refusal != nil)
    }

    @Test func aNotesEditorWithADateLineAbove() {
        #expect(Shape.endsPane("AXSplitter"), "the list of notes, past the splitter, isn't read")
        let note = Shape(role: "AXTextArea", selectsText: true, above: ["AXScrollArea", "AXGroup", "AXSplitGroup"],
                         pieces: [24])
        #expect(note.fieldRefusal == nil, "a text area: the field passes")
        #expect(note.refusal != nil, "a date line is no conversation")
    }

    @Test func aMailComposeBodyWithToAndSubjectFieldsAbove() {
        let mail = Shape(role: "AXTextArea", selectsText: true, above: ["AXScrollArea", "AXGroup", "AXSplitGroup"],
                         pieces: [3, 22, 3, 8, 18], fields: 2)
        #expect(mail.fieldRefusal == nil, "a text area: the field passes")
        #expect(mail.refusal != nil, "a form's fields were passed")
    }

    @Test func aNativeChatComposerWithFiveMessagesAbove() {
        let chat = Shape(role: "AXTextArea", selectsText: true, above: ["AXScrollArea", "AXGroup", "AXSplitGroup"],
                         pieces: fiveMessages)
        #expect(chat.isTextField)
        #expect(!chat.inPage)
        #expect(!chat.inToolbar)
        #expect(chat.fieldRefusal == nil)
        #expect(chat.refusal == nil, "the messages are used")
    }

    @Test func aSlackLikeComposerInAWebPage() {
        let above: [String?] = ["AXGroup", "AXGroup", "AXGroup", "AXGroup", "AXWebArea"]
        for pieces in [[42, 7, 35, 7, 19], [180]] {
            let slack = Shape(role: "AXTextArea", selectsText: true, above: above, pieces: pieces)
            #expect(slack.inPage)
            #expect(!slack.inToolbar)
            #expect(slack.fieldRefusal == nil, "\(pieces)")
            #expect(slack.refusal == nil, "the messages are used: \(pieces)")
        }
    }

    @Test func aBrowsersAddressBar() {
        let bar = Shape(role: "AXTextField", selectsText: true, above: ["AXGroup", "AXToolbar"], pieces: [])
        #expect(bar.isTextField)
        #expect(!bar.inPage)
        #expect(bar.inToolbar)
        #expect(bar.fieldRefusal != nil, "refused before anything is read")
        #expect(bar.refusal != nil)
    }

    @Test func aDialogWithATitleAndOnePrompt() {
        let dialog = Shape(role: "AXTextField", selectsText: true, above: ["AXGroup"], pieces: [16, 52])
        #expect(dialog.fieldRefusal == nil, "a text field: the field passes")
        #expect(dialog.refusal != nil, "a title and a prompt are no conversation")
    }
}

@Suite("Auto language: a read the shell refused")
struct ConversationRefusedReadAcceptanceTests {
    @Test func aRefusedReadLeavesTheFieldInTheAppsLastLanguage() {
        let rig = AutoLanguageRig(start: .english)
        for _ in 0..<2 {
            let field = rig.field(app: AutoLanguageApps.messenger)
            rig.answer(field, title: "Messenger", name: nil, messages: nil)
            rig.shiftTap(field)
            field.type("nihao ")
            #expect(field.language == .chinese)
        }
        let field = rig.field(app: AutoLanguageApps.messenger)
        #expect(field.language == .chinese, "the app's last language")
        #expect(rig.answer(field, title: "Messenger", name: nil, messages: nil), "no read of the conversation was asked")
        #expect(field.language == .chinese, "the refused read changed the field's language")
        rig.passTime(field)
        #expect(field.language == .chinese, "something changed it later")
        let read = rig.field(app: AutoLanguageApps.messenger)
        #expect(rig.answer(read, title: "Messenger", name: nil, messages: AutoLanguageMessages.english))
        #expect(read.language == .english)
    }
}

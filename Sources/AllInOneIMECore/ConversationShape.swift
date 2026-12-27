import Foundation

public struct ConversationShape: Equatable, Sendable {
    public var role: String?
    public var subrole: String?
    public var selectsText: Bool
    public var above: [String?]
    public var pieces: [Int]
    public var fields: Int

    public init(
        role: String?, subrole: String? = nil, selectsText: Bool = false, above: [String?] = [],
        pieces: [Int] = [], fields: Int = 0
    ) {
        self.role = role
        self.subrole = subrole
        self.selectsText = selectsText
        self.above = above
        self.pieces = pieces
        self.fields = fields
    }

    public enum Refusal: String, Sendable {
        case noTextField = "no text field"
        case searchField = "a search field"
        case toolbar = "a toolbar's field"
        case listItem = "an item in a list"
        case notConversation = "no conversation's shape"
        case unanswered = "not told in time"
    }

    static let fieldRoles: Set<String> = ["AXTextField", "AXTextArea", "AXComboBox"]
    public static let formFieldRoles: Set<String> = ["AXTextField", "AXComboBox"]
    public static let searchSubrole = "AXSearchField"
    static let listRoles: Set<String> = ["AXRow", "AXCell", "AXTable", "AXOutline", "AXList", "AXBrowser", "AXGrid"]
    static let several = 3

    public var inPage: Bool { above.last == "AXWebArea" }
    public var inToolbar: Bool { !inPage && above.contains("AXToolbar") }

    public var isTextField: Bool { role != "AXWebArea" && (role.map(Self.fieldRoles.contains) ?? false || selectsText) }

    public var fieldRefusal: Refusal? {
        if !isTextField { return .noTextField }
        if subrole == Self.searchSubrole { return .searchField }
        if inToolbar { return .toolbar }
        if !inPage, above.contains(where: { $0.map(Self.listRoles.contains) ?? false }) { return .listItem }
        return nil
    }

    public var refusal: Refusal? {
        if let refusal = fieldRefusal { return refusal }
        guard !inPage else { return nil }
        let counted = pieces.filter { $0 >= 2 }.count
        return counted >= Self.several && fields == 0 ? nil : .notConversation
    }

    public static func endsPane(_ role: String?) -> Bool { role == "AXSplitter" }
}

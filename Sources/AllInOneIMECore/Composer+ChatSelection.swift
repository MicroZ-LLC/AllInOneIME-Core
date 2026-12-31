import Foundation

public struct ChatTextSelection: Equatable, Sendable {
    public var row: Int
    public var range: Range<Int>
    public var text: String

    public init(row: Int, range: Range<Int>, text: String) {
        self.row = row
        self.range = range
        self.text = text
    }
}

extension Composer {
    public var chatSelection: String? { isQuestionChat ? chatTextSelection?.text : nil }

    public var chatSelected: ChatTextSelection? { isQuestionChat ? chatTextSelection : nil }

    public func selectChatText(row: Int, range: Range<Int>, text: String) -> [Effect] {
        guard isQuestionChat, !range.isEmpty, !text.isEmpty else { return clearChatSelection() }
        chatTextSelection = ChatTextSelection(row: row, range: range, text: text)
        refineEditor.deselect()
        return [.showPanel]
    }

    public func clearChatSelection() -> [Effect] {
        guard chatTextSelection != nil else { return [] }
        chatTextSelection = nil
        return [.showPanel]
    }

    func chatSelectionKey(_ event: KeyEvent, modifiers: Modifiers, primary: Modifiers) -> Response? {
        guard let selected = chatTextSelection else { return nil }
        let letter = event.charactersIgnoringModifiers.lowercased(), shortcut = modifiers.contains(primary)
        if modifiers == primary, letter == "c" { return .consumed([.copy(selected.text), .notice(messages.copied)]) }
        if modifiers == primary, letter == "x" { return .consumed() }
        let isReturn = event.key == .enter || event.key == .keypadEnter
        if shortcut, !isReturn, !["a", "c", "v", "x", "z", "r"].contains(letter),
            ![.arrow(.left), .arrow(.right), .backspace].contains(event.key)
        {
            return nil
        }
        chatTextSelection = nil
        if isReturn, modifiers == .shift { return .consumed(insertChatText(selected.text)) }
        if event.key == .escape || event.key == .backspace { return .consumed([.showPanel]) }
        return handleOtherKeyDown(event)
    }

    private func insertChatText(_ text: String) -> [Effect] {
        if typesResults { return finish(committing: "", selection: .replaced) + [.typeOut(text)] }
        return finish(committing: text)
    }
}

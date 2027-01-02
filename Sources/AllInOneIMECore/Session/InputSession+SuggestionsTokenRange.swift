import Foundation

extension InputSession {
    package var tokenInField: String {
        let (token, word) = (suggesting.token, composer.codeWord ?? "")
        return token.hasSuffix(word) ? String(token.dropLast(word.count)) : token
    }

    package var suggestionsShown: Bool { suggesting.shown }

    public func caretLeft() -> [SessionOutput] {
        collect {
            autocompleteLeft(.unseen)
            agentResultHide()
            suggestionsClicked()
        }
    }

    var suggestionsReplace: Bool { suggesting.ranges && !terminal }

    func suggestionsTokenRange() -> Range<Int>? {
        guard suggestionsReplace, let selected = suggesting.selected else { return nil }
        let length = suggesting.token.utf16.count
        guard suggesting.token == suggesting.selectedToken else {
            return suggesting.tokenStart.flatMap { $0 >= 0 ? $0..<($0 + length) : nil }
        }
        let start = selected.lowerBound - length
        guard start >= 0, suggesting.tokenStart.map({ $0 == start }) ?? true else { return nil }
        return start..<selected.upperBound
    }

    func suggestionsNothingPutIn(_ row: SuggestionRow) -> String {
        guard row.replaces else { return "all of it was typed already" }
        guard suggestionsReplace, let selected = suggesting.selected else {
            return terminal
                ? "a terminal tells nothing of where its text is, and no template follows the token"
                : "the field told no selection with the key, and no template follows the token"
        }
        let length = suggesting.token.utf16.count
        if suggesting.token == suggesting.selectedToken, selected.lowerBound < length {
            return "the token (\(length) characters) is longer than the text before the caret (\(selected.lowerBound)): "
                + "a key the field didn't get? Nothing put in its place"
        }
        return "where the token is in the field isn't known (the caret moved, or a key put in more than the token gained)"
    }
}

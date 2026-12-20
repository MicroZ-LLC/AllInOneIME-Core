import Foundation
import AllInOneIMECore

struct FieldReader {
    let field: HostField

    static let nearCaret = 100

    func context(wants: (FieldContext) -> FieldContext.Parts) -> FieldContext {
        var context = FieldContext(field: field.profile.field)
        while true {
            let missing = wants(context).subtracting(context.read)
            if missing.isEmpty { return context }
            read(missing, into: &context)
        }
    }

    func everything() -> FieldContext {
        var context = FieldContext(field: field.profile.field)
        read([.secure, .passwordField, .selectedRange, .selection, .text], into: &context)
        return context
    }

    func read(_ parts: FieldContext.Parts, into context: inout FieldContext) {
        if parts.contains(.secure) { context.secure = false }
        if parts.contains(.passwordField) {
            context.field?.secure = false
            context.passwordFieldUnknown = !field.profile.tellsPasswordField
        }
        if parts.contains(.selectedRange) { context.selectedRange = field.selectedRange() }
        if parts.contains(.selection) { context.selection = selection() }
        if parts.contains(.beforeCaret) { context.beforeCaret = beforeCaret() }
        if parts.contains(.text) { context.text = text(before: ReplyContext.Limits.fieldBefore, after: ReplyContext.Limits.fieldAfter) }
        context.read.formUnion(parts)
    }

    private func selection() -> Composer.Selection? {
        guard let range = field.selectedRange(), !range.isEmpty, let text = field.substring(range) else { return nil }
        return Composer.Selection(text: text, range: range)
    }

    private func beforeCaret() -> FieldContext.BeforeCaret {
        guard let caret = field.selectedRange() else { return .unknown }
        guard caret.isEmpty, caret.lowerBound > 0 else { return .nothing }
        guard let before = field.substring(caret.lowerBound - 1..<caret.lowerBound) else { return .unknown }
        return .text(before)
    }

    func text(before: Int, after: Int) -> FieldText? {
        guard let selected = field.selectedRange() else { return nil }
        let around = field.markedRange() ?? selected
        let length = field.length()
        let start = around.lowerBound, end = around.upperBound
        let beforeText = textBefore(start, span: before * 2)
        let afterText = textAfter(end, span: after * 2, length: length)
        guard beforeText != nil || afterText != nil else { return nil }
        return FieldText(before: beforeText ?? "", after: afterText ?? "")
    }

    private func textBefore(_ start: Int, span: Int) -> String? {
        let reach = min(start, span)
        guard reach > 0 else { return "" }
        if let text = field.substring(start - reach..<start) { return text }
        guard reach > Self.nearCaret else { return nil }
        return field.substring(start - Self.nearCaret..<start)
    }

    private func textAfter(_ end: Int, span: Int, length: Int) -> String? {
        if length > 0 {
            let count = min(span, max(length - end, 0))
            return count > 0 ? field.substring(end..<end + count) : ""
        }
        var (shortest, longest) = (0, min(span, Self.nearCaret))
        var found: String? = nil
        while shortest < longest {
            let middle = (shortest + longest + 1) / 2
            if let text = field.substring(end..<end + middle) {
                (shortest, found) = (middle, text)
            } else {
                longest = middle - 1
            }
        }
        return found ?? (shortest == 0 ? "" : nil)
    }
}

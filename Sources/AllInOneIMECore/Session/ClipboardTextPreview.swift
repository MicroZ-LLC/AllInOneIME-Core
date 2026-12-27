import Foundation

public enum ClipboardTextPreview {
    public static func body(_ text: String) -> String {
        let lines = text.split(omittingEmptySubsequences: false, whereSeparator: \.isNewline)
        guard let first = lines.firstIndex(where: { !isBlank($0) }),
            let last = lines.lastIndex(where: { !isBlank($0) })
        else { return "" }
        var kept = Array(lines[first...last])
        while kept[kept.count - 1].last?.isWhitespace == true { kept[kept.count - 1].removeLast() }
        return kept.joined(separator: "\n")
    }

    public static func lineCount(_ text: String) -> Int {
        let body = body(text)
        return body.isEmpty ? 0 : body.utf8.reduce(1) { $1 == UInt8(ascii: "\n") ? $0 + 1 : $0 }
    }

    public static func footer(lines: Int, hidden: Int, characters: Int, cut: Bool, language: String = UIText.language) -> String {
        let t = InterfaceWords(language: language)
        if cut, hidden > 0 {
            return hidden == 1
                ? t.tr("还有 1 行没显示 · 共 \(lines) 行", "1 more line not shown · \(lines) in all")
                : t.tr("还有 \(hidden) 行没显示 · 共 \(lines) 行", "\(hidden) more lines not shown · \(lines) in all")
        }
        if cut {
            return characters == 1
                ? t.tr("没有显示完 · 共 1 字", "Not all shown · 1 char")
                : t.tr("没有显示完 · 共 \(characters) 字", "Not all shown · \(characters) chars")
        }
        let count = lines == 1 ? t.tr("共 1 行", "1 line") : t.tr("共 \(lines) 行", "\(lines) lines")
        return count + " · " + (characters == 1 ? t.tr("1 字", "1 char") : t.tr("\(characters) 字", "\(characters) chars"))
    }

    public static func applies(fullText: String, rowText: String, truncated: Bool) -> Bool {
        let body = body(fullText)
        guard !body.isEmpty else { return false }
        if truncated || body.utf8.contains(UInt8(ascii: "\n")) { return true }
        var row = rowText.makeIterator()
        var line = body.drop(while: isSpace)
        while let character = line.popFirst() {
            guard let shown = row.next() else { return !isSpace(character) || !line.allSatisfy(isSpace) }
            if shown != (isSpace(character) ? " " : character) { return true }
        }
        return row.next() != nil
    }

    static func goesBeyondRow(_ text: String, rowLength: Int) -> Bool {
        let rest = text.drop(while: isSpace)
        guard rest.dropFirst(rowLength).allSatisfy(isSpace) else { return true }
        let head = rest.prefix(rowLength)
        return head.firstIndex(where: \.isNewline).map { !head[$0...].allSatisfy(isSpace) } ?? false
    }

    private static func isBlank(_ line: Substring) -> Bool { line.allSatisfy(\.isWhitespace) }

    private static func isSpace(_ character: Character) -> Bool {
        character.isWhitespace || character.unicodeScalars.contains { $0.properties.generalCategory == .control }
    }
}

extension ClipboardHistoryField.Row {
    var fullText: String? {
        guard case let .text(text, _) = self else { return nil }
        return text
    }
}

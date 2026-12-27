import Foundation

enum AnswerTags {
    private static let log = CoreLog(subsystem: "com.allinoneime.inputmethod.AllInOneIME", category: "ime")

    static func askingAgainOnce(
        request: [String],
        _ attempt: @escaping @Sendable (_ again: Bool) -> AsyncThrowingStream<ConversionUpdate, Error>
    )
        -> AsyncThrowingStream<ConversionUpdate, Error>
    {
        AsyncThrowingStream { continuation in
            let task = Task {
                do {
                    for again in [false, true] {
                        var tagsOnly = false
                        for try await update in attempt(again) {
                            let reading = read(text(of: update), final: update.isFinal)
                            if !update.isFinal {
                                if !isControl(reading, request: request, final: false) { continuation.yield(update) }
                                continue
                            }
                            guard isControl(reading, request: request, final: true) else {
                                continuation.yield(update)
                                continue
                            }
                            tagsOnly = true
                            if again {
                                var none = update
                                (none.result, none.rawText) = (.empty, "")
                                continuation.yield(none)
                            }
                        }
                        guard tagsOnly, !again else { break }
                        log.notice("AI answer: only control tags; asked again once")
                        try Task.checkCancellation()
                    }
                    continuation.finish()
                } catch {
                    continuation.finish(throwing: error)
                }
            }
            continuation.onTermination = { _ in task.cancel() }
        }
    }

    static func text(of update: ConversionUpdate) -> String {
        update.rawText.isEmpty ? update.result.versions.map(\.text).joined(separator: "\n") : update.rawText
    }

    enum Reading: Equatable {
        case words
        case tags([Element])
        case unended([Element])
    }

    struct Element: Equatable {
        var name: String
        var content: String?
        var closed: Bool
    }

    static let controlNames: Set = [
        "thinking", "think", "thought", "thoughts", "reasoning", "reasoning_effort", "reflection", "scratchpad",
        "inner_monologue", "internal_monologue", "thinking_budget", "max_thinking_length",
    ]

    static let contextNames: Set = [
        "intent", "reply_language", "selected_text", "their_message", "screenshot", "window", "field_before_caret",
        "field_after_caret", "page", "you_are_here", "surrounding", "under_pointer", "selection", "thread", "visible",
    ]

    static let answerNames: Set = ["answer", "final_answer", "result", "response", "output", "reply", "translation"]

    static let markupNames: Set = [
        "a", "abbr", "article", "aside", "b", "blockquote", "body", "br", "button", "caption", "circle", "code", "col", "dd",
        "del", "details", "div", "dl", "dt", "em", "figure", "footer", "form", "g", "h1", "h2", "h3", "h4", "h5", "h6", "head",
        "header", "hr", "html", "i", "img", "input", "ins", "kbd", "label", "li", "line", "link", "main", "mark", "meta", "nav",
        "ol", "option", "p", "path", "pre", "q", "rect", "s", "script", "section", "select", "small", "span", "strong",
        "style", "sub", "sup", "svg", "table", "tbody", "td", "text", "textarea", "th", "thead", "title", "tr", "u", "ul",
    ]
    static let markupWords = ["<", "html", "xml", "svg", "tag", "markup", "element", "标签", "标记", "元素"]

    static func request(_ command: Command, input: String, turns: [Refinement.Turn]) -> [String] {
        [input] + turns.map(\.instruction) + [command.custom?.prompt].compactMap { $0 }
    }

    static func isTagsOnly(_ text: String, request: [String]) -> Bool {
        isControl(read(text), request: request, final: true)
    }

    static let askAgainNote = "(Your last reply was only a tag, not an answer. Answer the message above.)"

    static func noted(_ message: String, again: Bool) -> String { again ? message + "\n\n" + askAgainNote : message }

    static func isControl(_ reading: Reading, request: [String], final: Bool) -> Bool {
        let elements: [Element]
        switch reading {
        case .words: return false
        case let .tags(all): elements = all
        case let .unended(all): elements = all
        }
        let asked = request.joined(separator: "\n").lowercased()
        let markup = markupWords.contains { asked.contains($0) }
        return !elements.isEmpty
            && elements.allSatisfy { element in
                if !final, element.content == nil, !element.closed { return true }
                let name = element.name.lowercased(), bare = String(name.split(separator: ":").last ?? Substring(name))
                if names(name, in: asked) { return false }
                if markupNames.contains(bare), markup || (final && elements.count == 1) { return false }
                if controlNames.contains(bare) { return true }
                if answerNames.contains(bare) { return false }
                if !element.closed, final { return false }
                return isValue(element.content)
            }
    }

    static func names(_ tag: String, in asked: String) -> Bool {
        var from = asked.startIndex
        while let found = asked.range(of: "<" + tag, range: from..<asked.endIndex) {
            guard let next = asked[found.upperBound...].first, next.isLetter || next.isNumber || "_-:.".contains(next) else { return true }
            from = found.upperBound
        }
        return false
    }

    static func isEmptyControl(_ text: String, request: [String]) -> Bool {
        if text.allSatisfy(\.isWhitespace) { return true }
        guard case let .tags(elements) = read(text), elements.allSatisfy({ $0.content == nil }) else { return false }
        return isControl(.tags(elements), request: request, final: true)
    }

    static func isValue(_ content: String?) -> Bool {
        guard let content = content?.trimmingCharacters(in: .whitespacesAndNewlines), !content.isEmpty else { return true }
        return content.count <= 16 && content.allSatisfy { $0.isASCII && ($0.isNumber || ".,-+%:/_".contains($0)) }
    }

    static func closing(_ name: String, in content: String, final: Bool) -> Range<String.Index>? {
        let escaped = NSRegularExpression.escapedPattern(for: name)
        guard let tag = try? NSRegularExpression(pattern: #"<\s*(/?)\s*\#(escaped)(?![\w:.-])(?:[^<>]*?(/?)>)?"#, options: .caseInsensitive)
        else { return nil }
        var depth = 1, first: Range<String.Index>?
        for match in tag.matches(in: content, range: NSRange(content.startIndex..., in: content)) {
            guard let range = Range(match.range, in: content) else { continue }
            if match.range(at: 1).length > 0 {
                let isWhole = content[range].last == ">" || content[range.upperBound...].allSatisfy(\.isWhitespace)
                guard isWhole else { continue }
                first = first ?? range
                depth -= 1
                if depth == 0 { return range }
            } else if match.range(at: 2).location != NSNotFound, match.range(at: 2).length == 0 {
                depth += 1
            }
        }
        return final ? first : nil
    }

    static func read(_ text: String, final: Bool = true) -> Reading {
        var rest = Substring(text), elements: [Element] = []
        while true {
            rest = rest.drop(while: \.isWhitespace)
            guard !rest.isEmpty else { return elements.isEmpty ? .words : .tags(elements) }
            guard rest.first == "<" else { return .words }
            let afterBracket = rest.dropFirst().drop(while: \.isWhitespace)
            let name = String(afterBracket.prefix { $0.isLetter || $0.isNumber || "_-:.".contains($0) })
            guard let first = name.first else { return afterBracket.isEmpty ? .unended(elements) : .words }
            guard first.isLetter else { return .words }
            let afterName = afterBracket.dropFirst(name.count)
            guard let close = afterName.firstIndex(of: ">") else {
                return afterName.contains("<") ? .words : .unended(elements + [Element(name: name, content: nil, closed: false)])
            }
            if afterName[..<close].contains("<") { return .words }
            if close > afterName.startIndex, afterName[afterName.index(before: close)] == "/" {
                elements.append(Element(name: name, content: nil, closed: true))
                rest = afterName[afterName.index(after: close)...]
                continue
            }
            let content = afterName[afterName.index(after: close)...]
            guard
                let end = closing(name, in: String(content), final: final).map({ range in
                    let whole = String(content)
                    return content.index(
                        content.startIndex, offsetBy: whole.distance(from: whole.startIndex, to: range.lowerBound))..<content.index(
                            content.startIndex, offsetBy: whole.distance(from: whole.startIndex, to: range.upperBound))
                })
            else {
                return .unended(elements + [Element(name: name, content: String(content), closed: false)])
            }
            let inside = String(content[..<end.lowerBound])
            if content[end].last == ">" {
                elements.append(Element(name: name, content: inside, closed: true))
                rest = content[end.upperBound...]
                continue
            }
            let tail = content[end.upperBound...].drop(while: \.isWhitespace)
            guard let bracket = tail.first else { return .unended(elements + [Element(name: name, content: inside, closed: false)]) }
            guard bracket == ">" else { return .words }
            elements.append(Element(name: name, content: inside, closed: true))
            rest = tail.dropFirst()
        }
    }
}

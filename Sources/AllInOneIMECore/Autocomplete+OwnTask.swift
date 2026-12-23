import Foundation

extension Autocomplete {
    static func speaksOfItsOwnTask(_ line: String) -> Bool {
        ownTask?.firstMatch(in: line, range: NSRange(line.startIndex..., in: line)) != nil
    }

    private static let ownTask = try? NSRegularExpression(pattern: "(?i)" + [
        #"\b(?:can['’]?t|cannot|can not|couldn['’]?t|unable to|no way to)\b[^.!?]{0,60}\bfrom (?:the|this|your) (?:text|context|conversation|chat)\b"#,
        #"(?:\bnot|n['’]t) enough (?:context|text)\b"#,
        #"\bhow (?:the|this|your) (?:text|sentence|message) (?:goes on|continues)\b"#,
        "(?:上下文|文本|原文|上文)[^。！？]{0,12}(?:无法|不能|没法|不足|不够|無法|沒法|不夠)",
        "(?:无法|不能|没法|無法|沒法)(?:从|根据|從|根據)[^。！？]{0,12}(?:上下文|文本|原文|上文)",
    ].joined(separator: "|"))
}

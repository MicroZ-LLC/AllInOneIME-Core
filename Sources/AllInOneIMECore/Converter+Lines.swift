import Foundation

extension Converter {
    static func lines(_ text: String, drafts: Bool = false, unfenced: Bool = false, complete: Bool = true) -> String {
        let lines = cleaned(text)
        let blocks = drafts ? QuestionChat.Drafts.blockLines(lines, complete: complete, unfenced: unfenced) : []
        var out: [String] = [], lastKept = false
        for (index, line) in lines.enumerated() {
            if line.trimmingCharacters(in: .whitespaces).hasPrefix("```"), !blocks.contains(index) { continue }
            if line.isEmpty, out.last?.isEmpty ?? true { continue }
            out.append(line)
            lastKept = index == lines.count - 1 && !line.isEmpty
        }
        while out.last?.isEmpty == true { out.removeLast() }
        let ended = drafts && !complete && !lastKept && QuestionChat.Drafts.lastMayChange(out, unfenced: unfenced)
        return out.joined(separator: "\n") + (ended ? "\n" : "")
    }

    static func cleaned(_ text: String) -> [String] {
        QuestionChat.Drafts.lines(text).map { line -> String in
            let cleaned = CandidateParser.stripControls(line.replacingOccurrences(of: "\t", with: "    "))
            return String(cleaned.reversed().drop(while: { $0 == " " }).reversed())
        }
    }

    static let maxOutputBytes = 32 * 1024

    static func finalResult(_ text: String, stopReason: String?, output: OutputLanguage? = .english,
                            translations: [OutputLanguage] = [], ofOneLine: Bool = true) -> ConversionResult {
        guard stopReason == "max_tokens" else {
            return CandidateParser.parse(text, isFinal: true, output: output, translations: translations, ofOneLine: ofOneLine)
        }
        var result = CandidateParser.parse(text, isFinal: false, output: output, translations: translations, ofOneLine: ofOneLine)
        result.versions = result.versions.filter { $0.isComplete }
        result.translations = result.translations.filter { $0.line.isComplete }
        result.rewrites = result.rewrites.filter { $0.line.isComplete }
        return result
    }
}

struct LRUCache: Sendable {
    let capacity: Int
    private var values: [String: ConversionResult] = [:]
    private var order: [String] = []

    init(capacity: Int) { self.capacity = capacity }

    mutating func get(_ key: String) -> ConversionResult? {
        guard let value = values[key] else { return nil }
        touch(key)
        return value
    }

    mutating func set(_ key: String, _ value: ConversionResult) {
        values[key] = value
        touch(key)
        while order.count > capacity {
            values.removeValue(forKey: order.removeFirst())
        }
    }

    private mutating func touch(_ key: String) {
        order.removeAll { $0 == key }
        order.append(key)
    }
}

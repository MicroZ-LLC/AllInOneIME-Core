import Foundation

enum ClipboardFilter {
    struct Key: Sendable {
        var text: String
        var spelled: String?
        var initials: String?
        var spelledU: String?
    }

    static let pinyinLength = 10_000

    static let atOnceLength = 8_192

    static func filtersAtOnce(_ rows: [ClipboardHistoryField.Row]) -> Bool {
        var length = 0
        for case let .text(text, _) in rows {
            length += text.utf8.count
            if length > atOnceLength { return false }
        }
        return true
    }

    final class Index: Sendable {
        private let keys: Task<[Key?], Never>
        private let workedOut: Locked<[Key?]?>

        init(_ rows: [ClipboardHistoryField.Row], language: String) {
            let workedOut = Locked<[Key?]?>(initialState: nil)
            self.workedOut = workedOut
            keys = Task(priority: .userInitiated) {
                var keys: [Key?] = []
                for row in rows {
                    guard !Task.isCancelled else { return keys }
                    keys.append(ClipboardFilter.key(row, language: language))
                }
                workedOut.withLock { $0 = keys }
                return keys
            }
        }

        deinit { keys.cancel() }

        func stop() { keys.cancel() }

        var stopped: Bool { keys.isCancelled }

        func rows(_ filter: String) async -> [Int]? {
            let keys = await keys.value
            var found: [Int] = []
            for (index, key) in keys.enumerated() {
                guard !Task.isCancelled else { return nil }
                if let key, matches(key, filter) { found.append(index) }
            }
            return found
        }

        func rowsNow(_ filter: String) -> [Int]? {
            workedOut.withLock { $0 }.map { keys in keys.indices.filter { keys[$0].map { matches($0, filter) } ?? false } }
        }

        static let waitLimit: TimeInterval = 0
    }

    static func key(_ row: ClipboardHistoryField.Row, language: String) -> Key? {
        switch row {
        case let .text(text, _):
            let text = folded(text), pinyin = pinyin(text)
            return Key(
                text: text, spelled: pinyin?.spelled, initials: pinyin?.initials,
                spelledU: pinyin.flatMap { $0.spelledU == $0.spelled ? nil : $0.spelledU })
        case let .keptImage(image, _):
            let words = InputSession.clipboardRowText(row, now: .distantPast, passesPasteKey: true, in: InterfaceWords(language: language))
                .text
            return Key(
                text: ["image", "图片", words, "\(image.width)×\(image.height)", "\(image.width)x\(image.height)"]
                    .joined(separator: " ").lowercased())
        case .image:
            let words = InputSession.clipboardRowText(row, now: .distantPast, passesPasteKey: true, in: InterfaceWords(language: language))
                .text
            return Key(text: ["image", "图片", words].joined(separator: " ").lowercased())
        case .permission:
            return nil
        }
    }

    static func matches(_ key: Key, _ filter: String) -> Bool {
        let filter = folded(filter)
        if key.text.contains(filter) { return true }
        guard let spelled = key.spelled, let initials = key.initials else { return false }
        let letters = filter.filter { !$0.isWhitespace }
        return !letters.isEmpty && (spelled.contains(letters) || initials.contains(letters) || key.spelledU?.contains(letters) == true)
    }

    static func folded(_ text: String) -> String {
        text.folding(options: [.caseInsensitive, .widthInsensitive], locale: nil).lowercased()
            .replacingOccurrences(of: "\u{3000}", with: " ")
    }

    static func pinyin(_ text: String) -> (spelled: String, initials: String, spelledU: String)? {
        guard text.containsHan else { return nil }
        var spelled = "", initials = "", spelledU = ""
        for (read, scalar) in text.unicodeScalars.prefix(pinyinLength).enumerated() {
            if read % 64 == 0, Task.isCancelled { return nil }
            guard !scalar.properties.isWhitespace else { continue }
            if scalar.properties.isIdeographic, let syllable = syllable(scalar), let initial = syllable.first {
                spelled += syllable
                spelledU += syllable.replacingOccurrences(of: "v", with: "u")
                initials.append(initial)
            } else {
                let lower = String(scalar).lowercased()
                spelled += lower
                initials += lower
                spelledU += lower
            }
        }
        return (spelled, initials, spelledU)
    }

    private static func syllable(_ scalar: Unicode.Scalar) -> String? {
        if let known = syllables.withLock({ $0[scalar] }) { return known.isEmpty ? nil : known }
        let latin =
            String(scalar).applyingTransform(.mandarinToLatin, reverse: false)?.decomposedStringWithCanonicalMapping
            .replacingOccurrences(of: "u\u{308}", with: "v", options: .literal)
            .applyingTransform(.stripDiacritics, reverse: false)?.lowercased().filter { $0.isASCII && $0.isLetter } ?? ""
        syllables.withLock { $0[scalar] = latin }
        return latin.isEmpty ? nil : latin
    }

    private static let syllables = Locked<[Unicode.Scalar: String]>(initialState: [:])
}

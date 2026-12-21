import Foundation
#if canImport(WinSDK)
import WinSDK
#endif

public struct RedactionSettings: Codable, Equatable, Sendable {
    public var enabled: Bool
    public var emails: Bool
    public var phones: Bool
    public var cards: Bool
    public var keys: Bool
    public var ips: Bool
    public var customWords: [String]

    public init(enabled: Bool = false, emails: Bool = true, phones: Bool = true, cards: Bool = true, keys: Bool = true,
                ips: Bool = true, customWords: [String] = []) {
        self.enabled = enabled
        self.emails = emails
        self.phones = phones
        self.cards = cards
        self.keys = keys
        self.ips = ips
        self.customWords = customWords
    }

    private enum CodingKeys: String, CodingKey { case enabled, emails, phones, cards, keys, ips, customWords }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        let d = RedactionSettings()
        enabled = try c.decodeIfPresent(Bool.self, forKey: .enabled) ?? d.enabled
        emails = try c.decodeIfPresent(Bool.self, forKey: .emails) ?? d.emails
        phones = try c.decodeIfPresent(Bool.self, forKey: .phones) ?? d.phones
        cards = try c.decodeIfPresent(Bool.self, forKey: .cards) ?? d.cards
        keys = try c.decodeIfPresent(Bool.self, forKey: .keys) ?? d.keys
        ips = try c.decodeIfPresent(Bool.self, forKey: .ips) ?? d.ips
        customWords = try c.decodeIfPresent([String].self, forKey: .customWords) ?? d.customWords
    }

    public static func words(from text: String) -> [String] {
        var seen = Set<String>()
        return text.split(whereSeparator: { ",，、;；\n".contains($0) })
            .map { $0.trimmingCharacters(in: .whitespaces) }
            .filter { !$0.isEmpty && seen.insert($0).inserted }
    }

    public static func edited(_ list: [String], field text: String, shown: [String]) -> [String] {
        edited(list, to: words(from: text), shown: shown)
    }

    public static func edited(_ list: [String], to typed: [String], shown: [String]) -> [String] {
        let removed = Set(shown).subtracting(typed)
        var out = list.filter { !removed.contains($0) }
        for word in typed where !shown.contains(word) && !out.contains(word) { out.append(word) }
        return out
    }
}

public struct Redaction: Sendable {
    public enum Kind: String, CaseIterable, Sendable {
        case email = "EMAIL", phone = "PHONE", card = "CARD", key = "KEY", ip = "IP", item = "ITEM"
    }

    public struct Hidden: Equatable, Sendable {
        public let kind: Kind
        public let number: Int
        public let value: String
        public var placeholder: String { "[\(kind.rawValue)_\(number)]" }

        public init(kind: Kind, number: Int, value: String) {
            self.kind = kind
            self.number = number
            self.value = value
        }
    }

    public struct Found: Equatable, Sendable {
        public let kind: Kind
        public let range: NSRange
    }

    public let settings: RedactionSettings
    public private(set) var hidden: [Hidden] = []
    public var count: Int { used.count }
    private var used = Set<String>()
    private var floors: [Kind: Int] = [:]
    public private(set) var texts: [(original: String, sent: String)] = []
    private var reserved = Set<String>()

    public init?(_ settings: RedactionSettings) {
        guard settings.enabled else { return nil }
        self.settings = settings
    }

    public init?(_ settings: RedactionSettings, known: [Hidden], numbers: [Kind: Int] = [:]) {
        self.init(settings)
        hidden = known
        floors = numbers
    }

    public var numbers: [Kind: Int] {
        hidden.reduce(into: floors) { $0[$1.kind] = max($0[$1.kind] ?? 0, $1.number) }
    }

    public static let note = "Some values in the text were replaced with placeholders in square brackets, such as "
        + "[EMAIL_1]. Keep every placeholder exactly as it is wherever the value belongs: the same brackets, letters and "
        + "number, never translated, changed or explained."

    public mutating func hide(_ inputs: [PromptText], found given: [[Found]]? = nil) -> [String] {
        for input in inputs { reserve(input.text) }
        return inputs.enumerated().map { index, input in
            let found = given?[index] ?? Self.find(input.text, settings: settings)
            let ns = input.text as NSString
            let placeholders = found.map { placeholder(for: Self.canonicalValue($0, ns: ns, customWords: settings.customWords, escapedLayers: input.escapedLayers), kind: $0.kind) }
            let out = NSMutableString(string: input.text)
            for (item, placeholder) in zip(found, placeholders).reversed() { replace(item, in: out, with: placeholder) }
            self.texts.append((input.text, out as String))
            return out as String
        }
    }

    private func replace(_ item: Found, in text: NSMutableString, with placeholder: String) {
        let matched = text.substring(with: item.range) as NSString
        let kept = ChatTranscript.times(in: matched as String).reduce(into: placeholder) { out, time in
            guard Self.find(matched.substring(with: ChatTranscript.timeContent(time)), settings: settings).isEmpty else { return }
            let spaced = time.location > 0 && UnicodeScalar(matched.character(at: time.location - 1))?.properties.isWhitespace == true
            let before = spaced ? 1 : 0
            out += matched.substring(with: NSRange(location: time.location - before, length: time.length + before))
        }
        text.replaceCharacters(in: item.range, with: kept)
    }

    private mutating func reserve(_ text: String) {
        let ns = text as NSString
        for match in Self.placeholderShaped.matches(in: text, range: NSRange(location: 0, length: ns.length)) {
            if let kind = Self.kind(named: ns.substring(with: match.range(at: 1))), let n = Int(ns.substring(with: match.range(at: 2))) {
                reserved.insert("\(kind.rawValue)_\(n)")
            }
        }
    }

    private mutating func placeholder(for value: String, kind: Kind) -> String {
        if let known = hidden.first(where: { $0.value == value }) {
            used.insert(known.placeholder)
            return known.placeholder
        }
        var number = max(hidden.filter { $0.kind == kind }.map(\.number).max() ?? 0, floors[kind] ?? 0) + 1
        while reserved.contains("\(kind.rawValue)_\(number)") { number += 1 }
        let entry = Hidden(kind: kind, number: number, value: value)
        hidden.append(entry)
        used.insert(entry.placeholder)
        return entry.placeholder
    }

    public func protect(_ request: ConverseRequest, sent: String) -> ConverseRequest {
        guard count > 0 else { return request }
        var out = request
        for i in out.system.indices { out.system[i].text = scrub(out.system[i].text) }
        for i in out.messages.indices.dropLast() {
            for j in out.messages[i].content.indices { out.messages[i].content[j].text = scrub(out.messages[i].content[j].text) }
        }
        if let last = out.messages.indices.last { out.messages[last].content = [.init(sent)] }
        if let last = out.system.indices.last { out.system[last].text += "\n\n" + Self.note }
        return out
    }

    public func scrub(_ text: String) -> String {
        var out = text
        for (original, sent) in texts.sorted(by: { $0.original.count > $1.original.count }) where original != sent && !original.isEmpty {
            out = out.replacingOccurrences(of: original, with: sent)
        }
        let ns = out as NSString
        let replaced = NSMutableString(string: out)
        for item in Self.find(out, settings: settings).reversed() {
            let value = Self.canonicalValue(item, ns: ns, customWords: settings.customWords)
            if let entry = hidden.first(where: { $0.value == value }) { replace(item, in: replaced, with: entry.placeholder) }
        }
        out = replaced as String
        for entry in hidden.sorted(by: { $0.value.count > $1.value.count }) where entry.kind != .item {
            out = out.replacingOccurrences(of: entry.value, with: entry.placeholder)
        }
        return out
    }

    public func allows(_ entry: JargonEntry) -> Bool {
        let text = entry.term + "\n" + entry.meaning
        return Self.find(text, settings: settings).isEmpty && scrub(text) == text
    }

    public func restore(_ text: String, complete: Bool = true) -> String {
        guard !hidden.isEmpty else { return text }
        var out = complete ? text : Self.holdingBack(text)
        for regex in [Self.bracketed, Self.unclosed, Self.bare] {
            let ns = out as NSString
            let replaced = NSMutableString(string: out)
            for match in regex.matches(in: out, range: NSRange(location: 0, length: ns.length)).reversed() {
                if regex == Self.unclosed, !unambiguous(match, in: ns) { continue }
                if let value = resolve(match, in: ns) { replaced.replaceCharacters(in: match.range, with: value) }
            }
            out = replaced as String
        }
        return out
    }

    private func unambiguous(_ match: NSTextCheckingResult, in text: NSString) -> Bool {
        guard let kind = Self.kind(named: text.substring(with: match.range(at: 1))) else { return false }
        let digits = text.substring(with: match.range(at: 3))
        return !hidden.contains { $0.kind == kind && String($0.number) != digits && String($0.number).hasPrefix(digits) }
    }

    public func restore(_ result: ConversionResult) -> ConversionResult {
        guard !hidden.isEmpty else { return result }
        func line(_ line: CandidateLine) -> CandidateLine {
            CandidateLine(restore(line.text, complete: line.isComplete), isComplete: line.isComplete)
        }
        var out = result
        out.versions = out.versions.map(line)
        out.translations = out.translations.map { Translation(language: $0.language, line: line($0.line)) }
        out.rewrites = out.rewrites.map { Rewrite(style: $0.style, line: line($0.line)) }
        return out
    }

    private func resolve(_ match: NSTextCheckingResult, in text: NSString) -> String? {
        let token = text.substring(with: match.range)
        guard let number = Int(text.substring(with: match.range(at: match.numberOfRanges - 1))),
              let kind = Self.kind(named: text.substring(with: match.range(at: 1))),
              match.numberOfRanges == 3 || Self.looksPlaceholder(match, in: text),
              !texts.contains(where: { $0.original.contains(token) }) else { return nil }
        return hidden.first { $0.kind == kind && $0.number == number }?.value
    }

    private static func looksPlaceholder(_ match: NSTextCheckingResult, in text: NSString) -> Bool {
        "[【［".contains(text.substring(with: NSRange(location: match.range.location, length: 1)))
            || text.substring(with: match.range(at: 2)) == "_"
    }

    public static func isAltered(_ text: String, original: String = "") -> Bool {
        let ns = text as NSString
        let all = NSRange(location: 0, length: ns.length)
        func own(_ match: NSTextCheckingResult) -> Bool { !original.isEmpty && original.contains(ns.substring(with: match.range)) }
        if bare.matches(in: text, range: all).contains(where: { !own($0) }) { return true }
        return (bracketed.matches(in: text, range: all) + unclosed.matches(in: text, range: all)).contains { match in
            guard !own(match) else { return false }
            let square = "[【［".contains(ns.substring(with: NSRange(location: match.range.location, length: 1)))
            let underscore = ns.substring(with: match.range(at: 2)) == "_"
            return kind(named: ns.substring(with: match.range(at: 1))) != nil ? square || underscore : square && underscore
        }
    }

    static func holdingBack(_ text: String) -> String {
        var out = text
        for regex in [partialBracket, partialBare] {
            if let tail = regex.firstMatch(in: out, range: NSRange(location: 0, length: (out as NSString).length)) {
                out = (out as NSString).substring(to: tail.range.location)
            }
        }
        return out
    }

    static let bracketed = try! NSRegularExpression(
        pattern: #"[\[【［(（]\s*(\p{L}[\p{L}\p{M}\-]{0,23}?)\s*([_\-\s]?)\s*(\d{1,3})\s*[\]】］)）]"#)
    static let unclosed = try! NSRegularExpression(
        pattern: #"[\[【［(（]\s*(\p{L}[\p{L}\p{M}\-]{0,23}?)\s*([_\-\s]?)\s*(\d{1,3})(?=$|\s|[.,;:!?。，；：！？、"'”’…])"#)
    static let bare = try! NSRegularExpression(
        pattern: #"(?<![\p{L}\p{N}_\[【［(（])(EMAIL|PHONE|CARD|KEY|IP|ITEM|WORD)_(\d{1,3})(?![\p{N}_])"#, options: .caseInsensitive)
    static let placeholderShaped = try! NSRegularExpression(
        pattern: #"(?<![\p{L}\p{N}])(\p{L}[\p{L}\p{M}\-]{0,23}?)\s*[_\-\s]?\s*(\d{1,3})(?!\p{N})"#)
    static let partialBracket = try! NSRegularExpression(
        pattern: #"[\[【［(（]\s*(?:\p{L}[\p{L}\p{M}\-]{0,23})?\s*[_\-\s]?\s*\d{0,3}\s*$"#)
    static let partialBare = try! NSRegularExpression(
        pattern: #"(?<![\p{L}\p{N}_])(?:E(?:M(?:A(?:I(?:L)?)?)?)?|P(?:H(?:O(?:N(?:E)?)?)?)?|C(?:A(?:R(?:D)?)?)?|K(?:E(?:Y)?)?"#
            + #"|I(?:P|T(?:E(?:M)?)?)?|W(?:O(?:R(?:D)?)?)?)(?:_\d{0,3})?$"#, options: .caseInsensitive)

    static func kind(named word: String) -> Kind? {
        let key = word.lowercased().replacingOccurrences(of: " ", with: "")
        if let kind = Kind(rawValue: key.uppercased()) { return kind }
        return synonyms.first { $0.value.contains(key) }?.key
    }

    private static let synonyms: [Kind: Set<String>] = [
        .email: ["e-mail", "mail", "邮箱", "邮件", "电子邮件", "电邮", "邮箱地址", "メール", "이메일", "correo", "courriel"],
        .phone: ["tel", "telephone", "电话", "手机", "号码", "电话号码", "手机号", "電話", "전화", "teléfono", "téléphone", "telefon", "telefono"],
        .card: ["卡", "卡号", "银行卡", "カード", "카드", "tarjeta", "carte", "karte"],
        .key: ["token", "密钥", "秘钥", "令牌", "キー", "키", "clave", "clé", "schlüssel"],
        .ip: ["ip地址", "ipaddress"],
        .item: ["word", "项", "项目", "条目", "內容", "内容", "項目", "词", "항목", "elemento", "élément", "element"],
    ]

    struct Folded {
        let text: String
        private let starts: [Int], ends: [Int]

        init(_ original: String) {
            var text = "", starts: [Int] = [], ends: [Int] = [], at = 0
            for character in original {
                let length = String(character).utf16.count
                let folded = character.isASCII ? String(character) : String(character).precomposedStringWithCompatibilityMapping
                for _ in folded.utf16 {
                    starts.append(at)
                    ends.append(at + length)
                }
                text += folded
                at += length
            }
            (self.text, self.starts, self.ends) = (text, starts, ends)
        }

        func original(_ range: NSRange) -> NSRange {
            guard range.length > 0, NSMaxRange(range) <= starts.count else { return range }
            let start = starts[range.location]
            return NSRange(location: start, length: ends[NSMaxRange(range) - 1] - start)
        }
    }

    public static func find(_ text: String, settings: RedactionSettings) -> [Found] {
        let times = ChatTranscript.times(in: text)
        return times.isEmpty ? search(text, settings: settings) : search(text, around: times, settings: settings)
    }

    private static func search(_ text: String, around times: [NSRange], settings: RedactionSettings) -> [Found] {
        let ns = text as NSString
        var untimed = "", origins: [Int] = [], next = 0
        for time in times + [NSRange(location: ns.length, length: 0)] {
            untimed += ns.substring(with: NSRange(location: next, length: time.location - next))
            origins += next..<time.location
            next = NSMaxRange(time)
        }
        let spanning = search(untimed, settings: settings).map { item in
            let start = origins[item.range.location]
            return Found(kind: item.kind, range: NSRange(location: start, length: origins[NSMaxRange(item.range) - 1] + 1 - start))
        }
        return merged((search(text, settings: settings) + spanning).sorted { $0.range.location < $1.range.location })
    }

    private static func search(_ text: String, settings: RedactionSettings) -> [Found] {
        let folded = Folded(text)
        let ns = folded.text as NSString
        let all = NSRange(location: 0, length: ns.length)
        var found: [Found] = []
        func add(_ kind: Kind, _ regex: NSRegularExpression, _ valid: (String) -> Bool = { _ in true }) {
            for match in regex.matches(in: folded.text, range: all) where match.range.length > 0 && valid(ns.substring(with: match.range)) {
                found.append(Found(kind: kind, range: match.range))
            }
        }
        for regex in wordRegexes(settings.customWords) { add(.item, regex) }
        found += wordsInAddresses(folded.text, words: settings.customWords)
        if settings.keys {
            add(.key, keyPrefixes)
            found += wrappedKeys(folded.text)
            add(.key, privateKey)
            add(.key, hex, isHexKey)
            for match in run.matches(in: folded.text, range: all) {
                for key in keys(inRun: ns.substring(with: match.range)) {
                    found.append(Found(kind: .key, range: NSRange(location: match.range.location + key.location, length: key.length)))
                }
            }
        }
        if settings.emails { add(.email, email) }
        if settings.cards { add(.card, card) { isCardNumber($0) && oneBreak($0) } }
        if settings.ips {
            add(.ip, ipv4)
            add(.ip, ipv6, isIPv6)
        }
        if settings.phones {
            add(.phone, internationalPhone) { (8...15).contains(digits($0)) && oneBreak($0) }
            for regex in phones { add(.phone, regex) { (9...15).contains(digits($0)) && oneBreak($0) } }
        }
        var kept: [Found] = []
        let ordered = found.enumerated().sorted {
            $0.element.range.length != $1.element.range.length ? $0.element.range.length > $1.element.range.length : $0.offset < $1.offset
        }
        for (_, item) in ordered where !kept.contains(where: { NSIntersectionRange($0.range, item.range).length > 0 }) {
            kept.append(item)
        }
        return merged(kept.sorted { $0.range.location < $1.range.location }.map { Found(kind: $0.kind, range: folded.original($0.range)) })
    }

    static let email = try! NSRegularExpression(pattern:
        #"(?<![A-Za-z0-9._%+\-])(?<!://)[A-Za-z0-9](?:[A-Za-z0-9._%+\-]*[A-Za-z0-9_%+\-])?@[A-Za-z0-9](?:[A-Za-z0-9\-]*[A-Za-z0-9])?"#
        + #"(?:\.[A-Za-z0-9](?:[A-Za-z0-9\-]*[A-Za-z0-9])?)*\.[A-Za-z]{2,24}(?![A-Za-z0-9\-]|\.[A-Za-z0-9]|:[A-Za-z0-9~/])"#)

    static let keyPrefixes = try! NSRegularExpression(pattern: #"(?<![A-Za-z0-9_\-])(?:"#
        + #"sk-ant-[A-Za-z0-9_\-]{20,}|sk-(?:proj|svcacct|admin)-[A-Za-z0-9_\-]{20,}|sk-[A-Za-z0-9]{20,}[A-Za-z0-9_\-]*"#
        + #"|(?:sk|pk|rk)_(?:live|test)_[A-Za-z0-9]{16,}|(?:AKIA|ASIA|AGPA|AIDA|AROA|ANPA|ANVA|AIPA)[0-9A-Z]{16}"#
        + #"|gh[pousr]_[A-Za-z0-9]{30,}|github_pat_[A-Za-z0-9_]{30,}|xox[abposr]-[0-9]+-[A-Za-z0-9\-]{8,}"#
        + #"|AIza[0-9A-Za-z_\-]{35}|glpat-[A-Za-z0-9_\-]{20,}|hf_[A-Za-z0-9]{30,}"#
        + #"|eyJ[A-Za-z0-9_\-]{8,}\.eyJ[A-Za-z0-9_\-]{8,}\.[A-Za-z0-9_\-]{8,})(?![A-Za-z0-9_\-])"#)
    static let privateKey = try! NSRegularExpression(
        pattern: #"-----BEGIN [A-Z0-9 ]*PRIVATE KEY-----[\s\S]*?-----END [A-Z0-9 ]*PRIVATE KEY-----"#)
    static let hex = try! NSRegularExpression(pattern: #"(?<![A-Za-z0-9])[0-9A-Fa-f]{32,}(?![A-Za-z0-9])"#)
    static func isHexKey(_ text: String) -> Bool { text.contains(where: \.isNumber) && text.contains(where: \.isLetter) }

    static let run = try! NSRegularExpression(pattern: #"(?<![A-Za-z0-9+/=_\-])[A-Za-z0-9+/=_\-]{20,}(?![A-Za-z0-9+/=_\-])"#)

    static func keys(inRun run: String) -> [NSRange] {
        let ns = run as NSString
        let separators: Set<Character> = run.contains("/") ? ["/"] : ["-", "_"]
        let segments = run.split(omittingEmptySubsequences: false, whereSeparator: { separators.contains($0) }).map(String.init)
        let ordinary = segments.map(isPathWord)
        let mass = zip(segments, ordinary).filter { $0.1 }.map(\.0.count).reduce(0, +)
        let path = ordinary.filter { $0 }.count >= 2 && mass * 2 >= segments.map(\.count).reduce(0, +)
        guard path || run.contains("/") else { return isKey(run) ? [NSRange(location: 0, length: ns.length)] : [] }
        var ranges: [NSRange] = [], at = 0
        for segment in segments {
            let length = (segment as NSString).length
            ranges.append(NSRange(location: at, length: length))
            at += length + 1
        }
        var marked = [Bool](repeating: false, count: segments.count)
        if path {
            var i = 0
            while i < segments.count {
                guard !ordinary[i] else { i += 1; continue }
                var end = i
                while end + 1 < segments.count, !ordinary[end + 1] { end += 1 }
                if NSMaxRange(ranges[end]) - ranges[i].location >= 8 {
                    var (a, b) = (i, end)
                    while a > 0, !ordinary[a - 1] || segments[a - 1].count < 6 { a -= 1 }
                    while b + 1 < segments.count, !ordinary[b + 1] || segments[b + 1].count < 6 { b += 1 }
                    for k in a...b { marked[k] = true }
                }
                i = end + 1
            }
        } else {
            for (k, segment) in segments.enumerated() {
                let shape = segment.wholeMatch(of: /[A-Z]?[a-z]+(?:[-_][a-z]+)*/) != nil
                marked[k] = !(segment.count >= 6 && shape && coverage(segment, strict: true) >= 0.8)
            }
        }
        var spans: [NSRange] = [], k = 0
        while k < segments.count {
            guard marked[k] else { k += 1; continue }
            var end = k
            while end + 1 < segments.count, marked[end + 1] { end += 1 }
            spans.append(NSRange(location: ranges[k].location, length: NSMaxRange(ranges[end]) - ranges[k].location))
            k = end + 1
        }
        return spans.filter { $0.length >= 16 && isKey(ns.substring(with: $0)) }
    }

    static func isPathWord(_ piece: String) -> Bool {
        if isOrdinaryPiece(piece) { return true }
        guard !piece.contains(where: \.isNumber), piece.filter(\.isLetter).count >= 3, coverage(piece) >= 0.5 else { return false }
        return !(piece.contains(where: \.isUppercase) && piece.contains(where: \.isLowercase)) || isCamelCase(piece)
    }

    static func isOrdinaryPiece(_ piece: String) -> Bool {
        guard !piece.isEmpty else { return false }
        if piece.wholeMatch(of: /[vV]?[0-9]+(?:[.x_\-][0-9]+)*/) != nil { return true }
        if piece.filter(\.isLetter).count >= 3, coverage(piece) >= 0.8 { return true }
        let parts = piece.split(whereSeparator: { $0 == "-" || $0 == "_" || $0 == "." }).map(String.init)
        guard parts.count >= 2 else { return false }
        let known = parts.filter { $0.wholeMatch(of: /[0-9]+/) != nil || ($0.filter(\.isLetter).count >= 3 && coverage($0) >= 0.8) }
        return known.count >= 2 && known.map(\.count).reduce(0, +) * 2 >= parts.map(\.count).reduce(0, +)
    }

    static func isKey(_ s: String) -> Bool {
        guard !isOrdinary(s) else { return false }
        return s.contains(where: \.isNumber) || (s.contains(where: \.isUppercase) && s.contains(where: \.isLowercase)) || s.count >= 32
    }

    static func isOrdinary(_ s: String) -> Bool {
        let letters = s.filter { $0.isASCII && $0.isLetter }
        guard !letters.isEmpty else { return true }
        let covered = coverage(s)
        guard covered < 0.8 else { return true }
        guard !s.contains(where: \.isNumber) else { return false }
        let mixed = letters.contains(where: \.isUppercase) && letters.contains(where: \.isLowercase)
        if mixed { return isCamelCase(s) && covered >= 0.4 }
        let vowels = Double(letters.filter { "aeiouAEIOU".contains($0) }.count) / Double(letters.count)
        return s.count < 32 || (0.3...0.6).contains(vowels)
    }

    nonisolated(unsafe) static let piece = /[A-Z]{2,}(?![a-z])|[A-Z]?[a-z]+|[A-Z]|[0-9]+/

    static func coverage(_ s: String, strict: Bool = false) -> Double {
        let pieces = s.matches(of: piece).map { String(s[$0.range]) }
        let pinyin = !s.contains(where: \.isUppercase)
        var letters = 0, covered = 0, joined = false
        for (i, piece) in pieces.enumerated() where piece.first?.isLetter == true {
            letters += piece.count
            let word = piece.lowercased()
            let after = i + 1 < pieces.count ? pieces[i + 1] : nil
            let next = after?.first?.isNumber == true ? after : nil
            let tone = next.map { $0.count == 1 && "12345".contains($0) } ?? (i == pieces.count - 1)
            let pair = after.map { $0.first?.isLetter == true && word.count + $0.count >= 4
                && RedactionWords.tech.contains(word + $0.lowercased()) } ?? false
            let tech = RedactionWords.tech.contains(word) && (!strict || word.count >= 3)
            if joined || pair || tech || next.map({ RedactionWords.tech.contains(word + $0) }) == true
                || (word.count >= (strict ? 4 : 3) && RedactionWords.isWordOrPair(word))
                || (pinyin && tone && RedactionWords.pinyin.contains(word)) {
                covered += piece.count
            }
            joined = pair
        }
        return letters == 0 ? 0 : Double(covered) / Double(letters)
    }

    static func isCamelCase(_ s: String) -> Bool {
        s.matches(of: piece).map { String(s[$0.range]) }.allSatisfy { piece in
            piece.count == 1 || (piece.allSatisfy(\.isUppercase) ? piece.count <= 5 : piece.lowercased().contains(where: { "aeiouy".contains($0) }))
        }
    }

    private static let gap = #"(?:[ \-]|[ \t]*\r?\n[ \t]*)"#
    private static func oneBreak(_ text: String) -> Bool { text.filter(\.isNewline).count <= 1 }

    static let card = try! NSRegularExpression(pattern: #"(?<![0-9\-.])[0-9](?:"# + gap + #"?[0-9]){12,18}(?![0-9\-]|\.[0-9])"#)

    static func isCardNumber(_ text: String) -> Bool {
        let d = text.filter(\.isNumber).compactMap(\.wholeNumberValue)
        guard (13...19).contains(d.count) else { return false }
        let prefix = d.prefix(4).reduce(0) { $0 * 10 + $1 }
        let two = prefix / 100
        let issuer = d[0] == 4 || (51...55).contains(two) || (2221...2720).contains(prefix) || two == 34 || two == 37
            || two == 36 || two == 38 || two == 30 || two == 35 || prefix == 6011 || (644...649).contains(prefix / 10)
            || two == 65 || two == 62
        guard issuer else { return false }
        let sum = d.reversed().enumerated().reduce(0) { total, item in
            let doubled = item.offset % 2 == 1 ? item.element * 2 : item.element
            return total + (doubled > 9 ? doubled - 9 : doubled)
        }
        return sum % 10 == 0
    }

    static let ipv4 = try! NSRegularExpression(pattern:
        #"(?<![A-Za-z0-9_.])(?:(?:25[0-5]|2[0-4][0-9]|1[0-9][0-9]|[1-9]?[0-9])\.){3}(?:25[0-5]|2[0-4][0-9]|1[0-9][0-9]|[1-9]?[0-9])"#
        + #"(?![A-Za-z0-9_]|\.[0-9])"#)
    static let ipv6 = try! NSRegularExpression(pattern: #"(?<![A-Za-z0-9_:.])(?:[0-9A-Fa-f]{0,4}:){2,7}[0-9A-Fa-f]{0,4}(?![A-Za-z0-9_:])"#)

    static func isIPv6(_ text: String) -> Bool {
        var address = in6_addr()
        guard inet_pton(AF_INET6, text, &address) == 1 else { return false }
        return text.split(separator: ":").count >= 2
    }

    static let internationalPhone = try! NSRegularExpression(pattern:
        #"(?<![A-Za-z0-9_+])\+[0-9]{1,3}(?:"# + gap + #"?\(?[0-9]{1,4}\)?){2,7}(?![0-9])"#)
    static let phones: [NSRegularExpression] = [
        #"(?:\([0-9]{3}\) ?|[0-9]{3}(?:[.]|"# + gap + #"))[0-9]{3}(?:[.]|"# + gap + #")[0-9]{4}"#,
        #"1[3-9][0-9](?:"# + gap + #"?[0-9]{4}){2}"#,
        #"0[0-9]{1,4}"# + gap + #"[0-9]{3,4}"# + gap + #"?[0-9]{3,4}"#,
    ].map { try! NSRegularExpression(pattern: #"(?<![A-Za-z0-9_.#/+\-])"# + $0 + #"(?![0-9]|[.\-][0-9])"#) }

    private static func digits(_ text: String) -> Int { text.filter(\.isNumber).count }
}

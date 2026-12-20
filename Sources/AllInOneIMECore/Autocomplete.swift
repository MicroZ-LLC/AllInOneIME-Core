import Foundation

public enum Autocomplete {
    public static let beforeLimit = 1500
    public static let afterLimit = 200
    public static let maxWords = 12
    public static let maxWideCharacters = 25
    public static let tabGrace: TimeInterval = 0.12
    public static let undoWindow: TimeInterval = 5
    public static let timeout: TimeInterval = 4
    public static let maxTokens = 48

    public enum Route: Equatable, Sendable {
        case onDevice
        case cloud(Provider)

        public var pause: TimeInterval { self == .onDevice ? 0.35 : 0.5 }
        public var late: TimeInterval { self == .onDevice ? 2 : 3 }
    }

    public static func route(_ config: Config) -> Route {
        offersCloud(config.provider) ? .cloud(config.provider) : .onDevice
    }

    public static func offersCloud(_ provider: Provider) -> Bool {
        provider != .apple && provider != .hosted
    }

    public struct Words: Sendable {
        let words: InterfaceWords

        public init(language: String) { words = InterfaceWords(language: language) }

        public func model(_ config: Config, onDeviceAvailable: @autoclosure () -> Bool = true) -> String {
            guard case let .cloud(provider) = route(config) else {
                return words.tr("本机 Apple Intelligence", "Apple Intelligence on this Mac") + (onDeviceAvailable() ? "" : words.tr("，不可用", ", not available"))
            }
            let model = (provider == .bedrock ? config.modelId : config.settings(for: provider).model ?? "")
                .trimmingCharacters(in: .whitespaces)
            return model.isEmpty ? provider.displayName : provider.displayName + " · " + model
        }

        public func destination(_ config: Config) -> String? {
            switch route(config) {
            case .cloud:
                let name = model(config)
                return config.redaction.enabled
                    ? words.tr("每次停顿会把光标所在行和它前面同一语言的最多 200 字（和光标后 200 字）发给 \(name)，先去掉隐藏词",
                               "Each pause sends the caret's line and up to 200 characters before it in the same language (and 200 after) to \(name), hidden words removed")
                    : words.tr("每次停顿会把光标所在行和它前面同一语言的最多 200 字（和光标后 200 字）发给 \(name)",
                               "Each pause sends the caret's line and up to 200 characters before it in the same language (and 200 after) to \(name)")
            case .onDevice:
                guard config.provider == .hosted else { return nil }
                return words.tr("用的是 Apple Intelligence；设置自己的 AI 服务，灰字来得更快",
                                "Uses Apple Intelligence; set your own AI provider for faster suggestions")
            }
        }
    }

    public static func isOn(in app: String?, config: Config, stopped: Bool) -> Bool {
        if let own = config.profile(for: app)?.autocomplete { return own }
        return config.autocomplete && !stopped && !isCodeEditor(app)
    }

    public static func isCodeEditor(_ app: String?) -> Bool { CodeEditors.contains(app) }

    public enum Blocker: Equatable, Sendable {
        case secureInput
        case terminal
        case remote
        case passwordManager
        case noAI
        case translating
        case composing
    }

    public static func blocker(in field: FieldInfo, secureInput: Bool, config: Config, composing: Bool, translating: Bool) -> Blocker? {
        if secureInput || field.secure { return .secureInput }
        if field.terminal { return .terminal }
        if EnglishWords.isRemote(field.app) { return .remote }
        if PasswordManagers.contains(field.app) { return .passwordManager }
        if !config.allowsAI(in: field.app) { return .noAI }
        if translating { return .translating }
        if composing { return .composing }
        return nil
    }

    public struct Context: Equatable, Sendable {
        public var before: String
        public var after: String

        public init(before: String, after: String = "") {
            self.before = before
            self.after = after
        }
    }

    public static func context(_ text: FieldText?, selection: Range<Int>? = nil, typed: String = "") -> Context? {
        if let selection, !selection.isEmpty { return nil }
        let before = text?.before ?? typed
        let after = text?.after ?? ""
        let rest = after.prefix { !$0.isNewline }
        guard rest.allSatisfy(\.isWhitespace) else { return nil }
        let line = caretLine(before)
        guard line.filter({ !$0.isWhitespace }).count >= 2, hasWord(line) else { return nil }
        if looksLikeNumbers(line) { return nil }
        return Context(before: String(before.suffix(beforeLimit)), after: following(after))
    }

    static func following(_ after: String) -> String {
        guard let start = after.firstIndex(where: { !$0.isWhitespace }) else { return "" }
        let end = after[start...].firstIndex(where: \.isNewline) ?? after.endIndex
        return String(after[..<end].prefix(afterLimit))
    }

    static func hasWord(_ line: String) -> Bool {
        if line.filter(\.isWide).count >= 2 { return true }
        var run = 0
        for character in line {
            if (character.isLetter || character.isNumber) && !character.isWide {
                run += 1
                if run >= 3 { return true }
            } else if run > 0 {
                return true
            }
        }
        return false
    }

    static func looksLikeNumbers(_ line: String) -> Bool {
        line.filter(\.isNumber).count >= 4 && !line.contains(where: \.isLetter)
    }

    static func caretLine(_ before: String) -> String {
        String(before[(before.lastIndex(where: \.isNewline).map(before.index(after:)) ?? before.startIndex)...])
    }

    static func languageText(_ before: String) -> String {
        let line = caretLine(before)
        return tokens(line).filter { $0.contains(where: \.isLetter) }.count >= 2 ? line : String(before.suffix(200))
    }

    public static func trimmed(_ raw: String, before: String, after: String = "") -> String? {
        var text = raw.replacingOccurrences(of: "\r\n", with: "\n")
        for tag in tags { text = text.replacingOccurrences(of: tag, with: "") }
        if let cut = tags.flatMap({ tag in (2..<tag.count).map { tag.prefix($0) } }).filter({ text.hasSuffix($0) && $0.first == "<" })
            .map(\.count).max() {
            text.removeLast(cut)
        }
        guard let first = text.split(separator: "\n", omittingEmptySubsequences: false).first(where: {
            !$0.trimmingCharacters(in: .whitespaces).isEmpty
        }) else { return nil }
        var line = String(first).replacingOccurrences(of: "\t", with: " ")
        line = line.filter { !$0.isNewline && $0.unicodeScalars.allSatisfy(KeyEvent.isPrintable) }
        line = stripQuotes(line)
        if line.contains(where: \.isWideLetter), !languageText(before).contains(where: \.isWideLetter) { return nil }
        if saysTheEndAgain(line, before: before) { return nil }
        line = droppingEcho(line, before: before)
        line = droppingUnfinishedWord(line, before: before)
        if copiesWhatFollows(line, after: after) { return nil }
        if gluesAWordOn(line, before: before, after: after) { return nil }
        let last = before.last
        if last == nil || last!.isWhitespace || last!.isWide {
            line = String(line.drop { $0 == " " })
        } else if needsSpace(line, before: before) {
            line = " " + line
        }
        line = cut(line)
        while line.last == " " { line.removeLast() }
        if copiesWhatWentBefore(line, before: before) { return nil }
        guard line.contains(where: { $0.isLetter || $0.isNumber }) else { return nil }
        return line
    }

    static let tags = ["<continuation>", "</continuation>", "<after>", "</after>", "<before>", "</before>", "<caret>", "```"]

    public static func isEnough(_ raw: String) -> Bool {
        let body = raw.drop { $0.isWhitespace || $0.isNewline }
        if body.contains(where: \.isNewline) { return true }
        let text = String(body)
        if sentenceEnd(in: text) != nil { return true }
        return words(in: text) > maxWords || text.filter(\.isWide).count > maxWideCharacters
    }

    static func needsSpace(_ line: String, before: String) -> Bool {
        guard let last = before.last, let next = line.first, next.isASCII, next.isLetter || next.isNumber else { return false }
        let start = String(line.prefix { $0.isASCII && $0.isLetter }).lowercased()
        if last.isASCII, last.isLetter {
            let end = lastWord(before).lowercased()
            guard !start.isEmpty else { return false }
            return !isWord(end + start) && (isWord(end) || endsWithContraction(before))
        }
        let afterDigit = before.dropLast().last?.isNumber == true
        switch last {
        case ",", ";", ":": return !(afterDigit && next.isNumber)
        case "!", "?", "…": return true
        case ".":
            if afterDigit && next.isNumber { return false }
            return next.isUppercase || next.isNumber || endsWithAbbreviation(before.dropLast()) || before.hasSuffix("...")
        default:
            return last.isNumber && isWord(start) && !unitsAfterNumbers.contains(start)
        }
    }

    static let shortWords: Set<String> = [
        "a", "i", "am", "an", "as", "at", "be", "by", "do", "go", "he", "hi", "if", "in", "is", "it", "me", "my", "no", "of",
        "oh", "ok", "on", "or", "so", "to", "up", "us", "we",
    ]

    static let unitsAfterNumbers: Set<String> = ["a", "am"]

    static func endsWithContraction(_ text: String) -> Bool {
        let end = lastWord(text)
        let rest = text.dropLast(end.count)
        guard ["s", "t", "d", "m", "ll", "re", "ve"].contains(end.lowercased()), let mark = rest.last, mark == "'" || mark == "’"
        else { return false }
        return rest.dropLast().last?.isLetter == true
    }

    static func cut(_ text: String) -> String {
        var out = text
        if let end = sentenceEnd(in: out) { out = String(out[..<end]) }
        var result = ""
        var words = 0, wide = 0
        var inWord = false
        for character in out {
            if character.isWide {
                wide += 1
                if wide > maxWideCharacters { break }
                inWord = false
            } else if character == " " {
                inWord = false
            } else if !inWord {
                inWord = true
                words += 1
                if words > maxWords { break }
            }
            result.append(character)
        }
        if result.count < out.count, !(result.last?.isWide ?? false) {
            if let space = result.lastIndex(of: " ") { result = String(result[..<space]) }
        }
        return result
    }

    static func sentenceEnd(in text: String) -> String.Index? {
        var index = text.startIndex
        while index < text.endIndex {
            let character = text[index]
            if "。！？.!?…".contains(character) {
                var end = text.index(after: index)
                while end < text.endIndex, "\"'”’」』）)]".contains(text[end]) { end = text.index(after: end) }
                let ends = "。！？".contains(character) || end == text.endIndex || text[end] == " "
                if ends, text[..<index].contains(where: { $0.isLetter || $0.isNumber }),
                   !(character == "." && endsWithAbbreviation(text[..<index])) { return end }
            }
            index = text.index(after: index)
        }
        return nil
    }

    static let abbreviations: Set<String> = ["mr", "mrs", "ms", "dr", "prof", "jr", "sr", "e.g", "i.e", "etc", "vs", "cf"]

    static func endsWithAbbreviation(_ text: Substring) -> Bool {
        let word = text.reversed().prefix { $0.isLetter || $0 == "." }
        return abbreviations.contains(String(word.reversed()).lowercased())
    }

    static func words(in text: String) -> Int {
        var count = 0, inWord = false
        for character in text {
            if character.isWide {
                inWord = false
            } else if character == " " {
                inWord = false
            } else if !inWord {
                inWord = true
                count += 1
            }
        }
        return count
    }

    static func stripQuotes(_ line: String) -> String {
        let pairs: [(Character, Character)] = [("\"", "\""), ("“", "”"), ("'", "'"), ("「", "」"), ("`", "`")]
        let trimmed = line.trimmingCharacters(in: .whitespaces)
        for (open, close) in pairs where trimmed.count >= 2 && trimmed.first == open && trimmed.last == close {
            let inner = String(trimmed.dropFirst().dropLast())
            return (line.first == " " ? " " : "") + inner
        }
        return line
    }

    static func droppingEcho(_ line: String, before: String) -> String {
        let candidate = line.drop { $0 == " " }
        let tail = before.suffix(200)
        var length = min(candidate.count, tail.count)
        while length > 0 {
            let prefix = candidate.prefix(length)
            let enough = prefix.count >= 8 || prefix.filter(\.isWide).count >= 3
            if enough, tail.hasSuffix(prefix) {
                return String(candidate.dropFirst(length))
            }
            length -= 1
        }
        return line
    }

    static func copiesWhatFollows(_ line: String, after: String) -> Bool {
        guard let next = after.split(whereSeparator: \.isNewline).first(where: { !$0.allSatisfy(\.isWhitespace) }) else { return false }
        let said = tokens(line), there = tokens(String(next))
        guard !said.isEmpty, !there.isEmpty else { return false }
        if there.starts(with: said) || said.starts(with: there) { return true }
        return said.count >= 2 && there.count > said.count
            && (1...(there.count - said.count)).contains { there[$0..<($0 + said.count)].elementsEqual(said) }
    }

    static func copiesWhatWentBefore(_ line: String, before: String) -> Bool {
        let said = tokens(line), text = tokens(before)
        var places: [String: [Int]] = [:]
        for (index, token) in text.enumerated() { places[token, default: []].append(index) }
        var copied = Array(repeating: false, count: said.count)
        for start in said.indices {
            let length = (places[said[start]] ?? []).map { place in zip(said[start...], text[place...]).prefix { $0 == $1 }.count }
                .max() ?? 0
            let run = start..<(start + length)
            if weight(said[run]) >= copiedRun { run.forEach { copied[$0] = true } }
        }
        let total = weight(said)
        return total > 0 && weight(said.indices.filter { copied[$0] }.map { said[$0] }) * 4 >= total * 3
    }

    static let copiedRun = 12

    static func weight<Tokens: Collection<String>>(_ tokens: Tokens) -> Int {
        tokens.reduce(0) { $0 + ($1.first?.isWide == true ? 2 : 3) }
    }

    static func tokens(_ text: String) -> [String] {
        var tokens: [String] = [], word = ""
        for character in text.lowercased() {
            if character.isWide || !(character.isLetter || character.isNumber) {
                if !word.isEmpty { tokens.append(word) }
                word = ""
                if character.isWide, character.isLetter || character.isNumber { tokens.append(String(character)) }
            } else {
                word.append(character)
            }
        }
        if !word.isEmpty { tokens.append(word) }
        return tokens
    }

    static func saysTheEndAgain(_ line: String, before: String) -> Bool {
        let said = line.lowercased().drop { !($0.isLetter || $0.isNumber) }
        let core = String(said.reversed().drop { !($0.isLetter || $0.isNumber) }.reversed())
        let text = before.lowercased()
        guard let first = core.first, text.hasSuffix(core) else { return false }
        guard let previous = text.dropLast(core.count).last else { return true }
        return first.isWide || !(previous.isLetter || previous.isNumber)
    }

    static func droppingUnfinishedWord(_ line: String, before: String) -> String {
        let typed = lastWord(before).lowercased(), said = line.lowercased()
        guard !typed.isEmpty, !isWord(typed) else { return line }
        if said.hasPrefix(typed) { return String(line.dropFirst(typed.count)) }
        let next = String(said.prefix { $0.isASCII && $0.isLetter })
        guard !next.isEmpty, !isWord(typed + next) else { return line }
        let overlap = (1..<typed.count).reversed().first { count in
            next.count > count && next.hasPrefix(typed.suffix(count)) && isWord(String(typed.dropLast(count)) + next)
        }
        return overlap.map { String(line.dropFirst($0)) } ?? line
    }

    static func gluesAWordOn(_ line: String, before: String, after: String = "") -> Bool {
        let typed = lastWord(before), next = String(line.prefix { $0.isASCII && $0.isLetter })
        guard let last = typed.last, let first = next.first else { return false }
        let (end, start) = (typed.lowercased(), next.lowercased())
        if isWord(end + start) || isWord(end) || endsWithContraction(before) { return false }
        if last.isLowercase && first.isUppercase { return true }
        if isWord(start) { return true }
        let field = before.dropLast(typed.count) + " " + after
        return field.split { !($0.isASCII && $0.isLetter) }.contains { $0.lowercased() == start }
    }

    static func lastWord(_ text: String) -> String {
        String(text.reversed().prefix { $0.isASCII && $0.isLetter }.reversed())
    }

    static func looksEnglish(_ text: String) -> Bool {
        var words = text.split { !($0.isASCII && $0.isLetter) }.map { $0.lowercased() }
        if let last = text.last, last.isASCII, last.isLetter { words.removeLast() }
        return words.isEmpty || words.filter(isWord).count * 2 >= words.count
    }

    static func isWord(_ word: String) -> Bool {
        shortWords.contains(word) || RedactionWords.isEnglish(word)
    }

    public enum TabUse: Equatable, Sendable {
        case accept
        case passOn
    }

    public static func tab(_ event: KeyEvent, shownFor: TimeInterval) -> TabUse? {
        guard event.key == .tab else { return nil }
        guard event.modifiers.subtracting(.capsLock).subtracting(.sides).isEmpty else { return .passOn }
        return shownFor < tabGrace ? .passOn : .accept
    }

    public struct Typed: Equatable, Sendable {
        public private(set) var text = ""

        public init() {}

        public mutating func add(_ typed: String) {
            text += typed
            if text.utf8.count > Autocomplete.beforeLimit { text = String(text.suffix(Autocomplete.beforeLimit)) }
        }

        public mutating func backspace() {
            if !text.isEmpty { text.removeLast() }
        }

        public mutating func forget() { text = "" }
    }

    public struct Rhythm: Equatable, Sendable {
        static let kept = 40
        static let enough = 5
        static let stop: TimeInterval = 1.5
        public static let longest: TimeInterval = 1.2

        public private(set) var intervals: [TimeInterval] = []
        private var last: TimeInterval?

        public init() {}

        public mutating func key(at time: TimeInterval) {
            if let last, time >= last, time - last < Self.stop {
                intervals.append(time - last, keepingLast: Self.kept)
            }
            last = time
        }

        public var median: TimeInterval? {
            guard intervals.count >= Self.enough else { return nil }
            let sorted = intervals.sorted()
            let middle = sorted.count / 2
            return sorted.count % 2 == 1 ? sorted[middle] : (sorted[middle - 1] + sorted[middle]) / 2
        }

        public func pause(_ base: TimeInterval) -> TimeInterval {
            guard let median else { return base }
            return max(base, min(median * 1.5, Self.longest))
        }
    }

    public struct Cache: Equatable, Sendable {
        public struct Entry: Equatable, Sendable {
            public var before: String
            public var after: String
            public var app: String?
            public var text: String

            public init(_ text: String, for context: Context, in app: String?) {
                (before, after, self.app, self.text) = (context.before, context.after, app?.lowercased(), text)
            }

            func isFor(_ context: Context, in app: String?) -> Bool {
                after == context.after && self.app == app?.lowercased()
            }
        }

        public static let capacity = 20
        static let matched = 200

        public private(set) var entries: [Entry] = []
        public private(set) var rejected: [Entry] = []

        public init() {}

        public mutating func add(_ entry: Entry) {
            entries.removeAll { $0.before == entry.before && $0.after == entry.after && $0.app == entry.app }
            entries.append(entry, keepingLast: Self.capacity)
        }

        public mutating func add(_ text: String, after before: String) {
            add(Entry(text, for: Context(before: before), in: nil))
        }

        public func kept(for context: Context, in app: String?) -> (rest: String, entry: Entry)? {
            for entry in entries.reversed() where entry.isFor(context, in: app) {
                for typed in 0..<entry.text.count where matches(entry, typed: typed, before: context.before) {
                    let rest = String(entry.text.dropFirst(typed))
                    if !isRejected(rest, for: context, in: app) { return (rest, entry) }
                    break
                }
            }
            return nil
        }

        public func rest(after before: String) -> String? {
            kept(for: Context(before: before), in: nil)?.rest
        }

        public mutating func reject(_ entry: Entry) {
            entries.removeAll { $0.before == entry.before && $0.after == entry.after && $0.app == entry.app }
            rejected.removeAll { $0 == entry }
            rejected.append(entry, keepingLast: Self.capacity)
        }

        public func isRejected(_ text: String, for context: Context, in app: String?) -> Bool {
            let words = Self.words(text)
            return rejected.contains { entry in
                entry.isFor(context, in: app) && (0..<entry.text.count).contains { typed in
                    matches(entry, typed: typed, before: context.before) && Self.words(entry.text.dropFirst(typed)) == words
                }
            }
        }

        static func words<S: StringProtocol>(_ text: S) -> String {
            var words = text.trimmingCharacters(in: .whitespaces)
            while let last = words.last, ".!?…。！？".contains(last) { words.removeLast() }
            return words
        }

        private func matches(_ entry: Entry, typed: Int, before: String) -> Bool {
            let along = entry.text.prefix(typed)
            guard before.hasSuffix(along) else { return false }
            let earlier = before.dropLast(along.count)
            let length = min(Self.matched, entry.before.count, earlier.count)
            return earlier.suffix(length) == entry.before.suffix(length)
                && (length == Self.matched || earlier.count == entry.before.count)
        }
    }

    public struct Learning: Codable, Equatable, Sendable {
        public static let window = 30

        public struct App: Codable, Equatable, Sendable {
            public var outcomes: [Bool] = []
            public var stopped = false
            public var dismissedInARow = 0

            public init() {}
        }

        public var apps: [String: App] = [:]

        public init() {}

        public mutating func record(_ taken: Bool, in app: String, mayStop: Bool = true) -> Bool {
            let key = app.lowercased()
            var entry = apps[key] ?? App()
            entry.outcomes.append(taken, keepingLast: Self.window)
            entry.dismissedInARow = taken ? 0 : entry.dismissedInARow + 1
            return settle(entry, key, mayStop: mayStop)
        }

        public mutating func takenBack(in app: String, mayStop: Bool = true) -> Bool {
            let key = app.lowercased()
            guard var entry = apps[key], entry.outcomes.last == true else { return false }
            entry.outcomes[entry.outcomes.count - 1] = false
            entry.dismissedInARow += 1
            return settle(entry, key, mayStop: mayStop)
        }

        private mutating func settle(_ entry: App, _ key: String, mayStop: Bool) -> Bool {
            var entry = entry
            let stops = mayStop && !entry.stopped && entry.outcomes.count >= Self.window && !entry.outcomes.contains(true)
            if stops { entry.stopped = true }
            apps[key] = entry
            return stops
        }

        public func stopped(_ app: String?) -> Bool {
            guard let app else { return false }
            return apps[app.lowercased()]?.stopped == true
        }

        public mutating func restart() { apps = [:] }

        public mutating func forget(_ app: String) { apps[app.lowercased()] = nil }

        public func pause(_ base: TimeInterval, in app: String?) -> TimeInterval {
            let streak = app.flatMap { apps[$0.lowercased()]?.dismissedInARow } ?? 0
            return base * (1 + Double(min(streak, 10)) / 10)
        }
    }

    public struct Metrics: Codable, Equatable, Sendable {
        public var asked = 0
        public var shown = 0
        public var fromCache = 0
        public var accepted = 0
        public var typedThrough = 0
        public var dismissed = 0
        public var shownCharacters = 0
        public var acceptedCharacters = 0
        public var undone = 0
        public var late = 0
        public var failed = 0
        public var latencies: [Int] = []
        public var stoppedApps = 0
        public var turnedOn = 0
        public var turnedOffWithinADay = 0
        public var lastTurnedOn: Date?
        public var cloudInputTokens = 0
        public var cloudOutputTokens = 0

        public init() {}

        static let latenciesKept = 200

        public mutating func shown(_ text: String, after seconds: TimeInterval, fromCache cached: Bool) {
            shown += 1
            shownCharacters += text.count
            if cached { fromCache += 1 }
            latencies.append(Int((seconds * 1000).rounded()), keepingLast: Self.latenciesKept)
        }

        public mutating func switched(on: Bool, at date: Date) {
            if on {
                turnedOn += 1
                lastTurnedOn = date
            } else if let since = lastTurnedOn {
                if date.timeIntervalSince(since) < 24 * 3600 { turnedOffWithinADay += 1 }
                lastTurnedOn = nil
            }
        }

        public var acceptance: Double? { shown == 0 ? nil : Double(accepted) / Double(shown) }
        public var acceptedShare: Double? { shownCharacters == 0 ? nil : Double(acceptedCharacters) / Double(shownCharacters) }
        public var p90: Int? {
            guard !latencies.isEmpty else { return nil }
            let sorted = latencies.sorted()
            return sorted[min(sorted.count - 1, Int((Double(sorted.count) * 0.9).rounded(.up)) - 1)]
        }
        public var undoneShare: Double? { accepted + undone == 0 ? nil : Double(undone) / Double(accepted + undone) }
        public var offWithinADayShare: Double? { turnedOn == 0 ? nil : Double(turnedOffWithinADay) / Double(turnedOn) }

        public func summary(language: String) -> String? {
            guard let acceptance else { return nil }
            let t = InterfaceWords(language: language)
            let percent = Int((acceptance * 100).rounded())
            var line = t.tr("已显示 \(shown) 次 · 接受 \(percent)%", "Shown \(shown) times · \(percent)% taken")
            if let p90 { line += t.tr(" · 九成在 \(p90) ms 内", " · 90% within \(p90) ms") }
            return line
        }
    }
}

extension Character {
    var isWide: Bool {
        guard let scalar = unicodeScalars.first else { return false }
        switch scalar.value {
        case 0x3040...0x30FF, 0x3400...0x4DBF, 0x4E00...0x9FFF, 0xF900...0xFAFF, 0xAC00...0xD7AF, 0x20000...0x2FA1F,
             0x3000...0x303F, 0xFF01...0xFF60:
            return true
        default:
            return false
        }
    }

    var isWideLetter: Bool { isWide && isLetter }
}

extension Array {
    mutating func append(_ element: Element, keepingLast limit: Int) {
        append(element)
        if count > limit { removeFirst(count - limit) }
    }
}

public final class AutocompleteStore: @unchecked Sendable {
    private struct State {
        var cache = Autocomplete.Cache()
        var learning = Autocomplete.Learning()
        var metrics = Autocomplete.Metrics()
        var said: Set<String> = []
        var prewarmed: TimeInterval?
        var switchSeen: Bool?
        var writeWaiting = false
        var rhythm = Autocomplete.Rhythm()
    }

    static let learningKey = "autocompleteLearning"
    static let metricsKey = "autocompleteMetrics"
    static let switchKey = "autocompleteSwitch"
    static let prewarmEvery: TimeInterval = 60
    public static let writeDelay: TimeInterval = 2
    private static let writes = DispatchQueue(label: "com.allinoneime.autocomplete.store", qos: .utility)

    private let state: Locked<State>
    private let defaults: any KeyValueStore
    private let delay: TimeInterval

    public init(defaults: any KeyValueStore = MemoryKeyValueStore(), writeDelay: TimeInterval = AutocompleteStore.writeDelay) {
        let found = Self.kept(in: defaults)
        self.defaults = found.defaults
        delay = writeDelay
        var initial = State()
        (initial.learning, initial.metrics) = (found.learning ?? initial.learning, found.metrics ?? initial.metrics)
        initial.switchSeen = defaults.string(forKey: Self.switchKey).flatMap { ["on": true, "off": false][$0] }
        state = Locked(initialState: initial)
    }

    public var learning: Autocomplete.Learning { state.withLock { $0.learning } }
    public var metrics: Autocomplete.Metrics { state.withLock { $0.metrics } }

    public func count(_ change: (inout Autocomplete.Metrics) -> Void) {
        state.withLock { change(&$0.metrics) }
        keepSoon()
    }

    @discardableResult
    public func learn<T>(_ change: (inout Autocomplete.Learning) -> T) -> T {
        let result = state.withLock { change(&$0.learning) }
        keepSoon()
        return result
    }

    private func keepSoon() {
        let first = state.withLock { state -> Bool in
            defer { state.writeWaiting = true }
            return !state.writeWaiting
        }
        guard first else { return }
        Self.writes.asyncAfter(deadline: .now() + delay) { self.flush() }
    }

    public func flush() {
        let (metrics, learning) = state.withLock { state in
            state.writeWaiting = false
            return (state.metrics, state.learning)
        }
        let encoder = JSONEncoder()
        if let data = try? encoder.encode(metrics) { defaults.set(data, forKey: Self.metricsKey) }
        if let data = try? encoder.encode(learning) { defaults.set(data, forKey: Self.learningKey) }
    }

    public func switched(on: Bool, at date: Date = Date()) {
        keepSeen(on)
        count { $0.switched(on: on, at: date) }
        if on { learn { $0.restart() } }
    }

    public func saw(switch on: Bool, at date: Date = Date()) {
        let before = state.withLock { $0.switchSeen }
        guard before != on else { return }
        if before == nil { keepSeen(on) } else { switched(on: on, at: date) }
    }

    private func keepSeen(_ on: Bool) {
        let changed = state.withLock { state -> Bool in
            defer { state.switchSeen = on }
            return state.switchSeen != on
        }
        if changed { defaults.set(on ? "on" : "off", forKey: Self.switchKey) }
    }

    @discardableResult
    public func keep(_ entry: Autocomplete.Cache.Entry) -> Bool {
        state.withLock { state in
            guard !state.cache.isRejected(entry.text, for: Autocomplete.Context(before: entry.before, after: entry.after),
                                          in: entry.app) else { return false }
            state.cache.add(entry)
            return true
        }
    }

    public func kept(for context: Autocomplete.Context, in app: String?) -> (rest: String, entry: Autocomplete.Cache.Entry)? {
        state.withLock { $0.cache.kept(for: context, in: app) }
    }

    public func reject(_ entry: Autocomplete.Cache.Entry) {
        state.withLock { $0.cache.reject(entry) }
    }

    public func stopped(in app: String?) -> Bool {
        state.withLock { $0.learning.stopped(app) }
    }

    public func pause(_ base: TimeInterval, in app: String?) -> TimeInterval {
        state.withLock { $0.learning.pause($0.rhythm.pause(base), in: app) }
    }

    public func keyTyped(at time: TimeInterval) {
        state.withLock { $0.rhythm.key(at: time) }
    }

    public func once(_ key: String) -> Bool {
        state.withLock { $0.said.insert(key).inserted }
    }

    func prewarmDue(at now: TimeInterval) -> Bool {
        state.withLock { state in
            if let last = state.prewarmed, now - last < Self.prewarmEvery { return false }
            state.prewarmed = now
            return true
        }
    }
}

extension Prompt {
    public static let autocompleteVersion = 3

    static func autocompleteSystem(app: String?, spaced: Bool = true) -> String {
        let place: String
        switch AppClass(app: app) {
        case .chat: place = "a chat message"
        case .mail: place = "an email"
        case .other: place = "a document or a text field"
        }
        let start = spaced
            ? "If the text stops inside a word, first finish that word, with no space before it; otherwise start with a "
                + "space before the next word (none in Chinese or Japanese)."
            : "If the text stops inside a word, first finish that word. Never start with a space: one is put in where a "
                + "new word starts."
        return """
            You are the autocomplete of a text field: you suggest the next words the user is about to type, shown in gray \
            after the caret. The text is \(place). The text before the caret is between <before> and </before>. The text \
            between <after> and </after>, if any, is already in the field after the caret: never write it.

            Rules:
            - Answer with only the words that come right after the caret, as plain text: no tags, no quotes, no \
            explanations.
            - Write as the user, going on with their own text: never reply to it, answer it or greet them.
            - \(start)
            - Never repeat the text before the caret.
            - Use the same language, tone and style as the text.
            - At most one sentence, ending where that sentence ends; at most \(Autocomplete.maxWords) words (\
            \(Autocomplete.maxWideCharacters) characters in Chinese or Japanese).
            - If you can't tell how it goes on, answer with nothing at all.
            """
    }

    typealias AutocompleteExample = (context: Autocomplete.Context, answer: String)

    static let autocompleteEnglishExamples: [AutocompleteExample] = [
        (.init(before: "Can we push the deadline to"), " next Wednesday?"),
        (.init(before: "Hi Mark,\nJust a quick reminder about", after: "\nCheers,"), " the budget review on Friday."),
        (.init(before: "Thank you for the invitation."), " I would be happy to join."),
        (.init(before: "Please review the attached docu"), "ment before our call."),
    ]
    static let autocompleteChineseExamples: [AutocompleteExample] = [
        (.init(before: "这周五晚上我们"), "一起去吃火锅吧？"),
        (.init(before: "下班后我打算", after: "\n别忘了带钥匙"), "去超市买点水果。"),
        (.init(before: "感谢大家的支持，"), "我们下周会公布最终结果。"),
    ]

    static func autocompleteExamples(for before: String, spaced: Bool = true,
                                     chinese: ChineseCharacters = .simplified) -> [AutocompleteExample] {
        let text = Autocomplete.languageText(before)
        if text.unicodeScalars.contains(where: { (0x3040...0x30FF).contains($0.value) || (0xAC00...0xD7AF).contains($0.value) }) {
            return []
        }
        if text.contains(where: \.isWideLetter) {
            let written = chinese.language.written
            return autocompleteChineseExamples.map { example in
                (.init(before: written(example.context.before), after: written(example.context.after)), written(example.answer))
            }
        }
        guard AppleModel.mostlyLatin(text) else { return [] }
        return spaced ? autocompleteEnglishExamples : autocompleteEnglishExamples.map { ($0.context, String($0.answer.drop { $0 == " " })) }
    }

    public static func autocompleteRequest(_ context: Autocomplete.Context, app: String?, onDevice: Bool = false,
                                           chinese: ChineseCharacters = .simplified) -> ConverseRequest {
        let text = Autocomplete.languageText(context.before)
        let english = AppleModel.mostlyLatin(text) && !text.contains(where: \.isWideLetter) && Autocomplete.looksEnglish(text)
        let spaced = !onDevice || !english
        let examples = onDevice ? autocompleteExamples(for: context.before, spaced: spaced, chinese: chinese).flatMap { example in
            [ConverseRequest.Message(role: "user", text: autocompleteMessage(example.context)),
             ConverseRequest.Message(role: "assistant", text: example.answer)]
        } : []
        return ConverseRequest(system: [.init(autocompleteSystem(app: app, spaced: spaced))],
                               messages: examples + [.init(role: "user", text: autocompleteMessage(context))],
                               inferenceConfig: .init(maxTokens: Autocomplete.maxTokens, temperature: 0.2))
    }

    static func autocompleteMessage(_ context: Autocomplete.Context) -> String {
        "<before>\(Autocomplete.sent(context.before))</before>" + (context.after.isEmpty ? "" : "\n<after>\(context.after)</after>")
    }
}

extension Autocomplete {
    public struct Answer: Equatable, Sendable {
        public var text: String?
        public var before: String
        public var route: Route
        public var inputTokens: Int?
        public var outputTokens: Int?

        public init(text: String?, before: String, route: Route, inputTokens: Int? = nil, outputTokens: Int? = nil) {
            self.text = text
            self.before = before
            self.route = route
            self.inputTokens = inputTokens
            self.outputTokens = outputTokens
        }
    }
}

extension Autocomplete {
    enum Thinking: Equatable, Sendable {
        case disabled
        case betweenTools
        case alwaysOn
        case none

        var fields: ConverseRequest.ModelFields? {
            switch self {
            case .disabled: return ConverseRequest.ModelFields(thinking: .init(type: "disabled"))
            case .betweenTools: return ConverseRequest.ModelFields(thinking: .init(type: "between_tools"))
            case .alwaysOn, .none: return nil
            }
        }
    }

    static func thinking(of model: String) -> Thinking {
        let id = model.lowercased()
        if id.contains("claude-fable") || id.contains("claude-mythos") { return .alwaysOn }
        for family in ["haiku", "sonnet", "opus"] {
            guard let start = id.range(of: "claude-\(family)-") else { continue }
            let parts = id[start.upperBound...].split(separator: "-", omittingEmptySubsequences: false)
            guard let major = parts.first.flatMap({ Int($0) }) else { return .none }
            let minor = parts.dropFirst().first.flatMap { $0.count == 1 ? Int($0) : nil } ?? 0
            let version = major * 10 + minor
            switch (family, version) {
            case (_, ..<50): return .none
            case ("haiku", 55), ("sonnet", 50), ("opus", 50): return .disabled
            case ("sonnet", 55): return .betweenTools
            default: return .alwaysOn
            }
        }
        return .none
    }

    static func lowestEffort(_ effort: String?) -> String? {
        let levels = ["none", "minimal", "low", "medium", "high", "xhigh", "max"]
        guard let set = effort?.trimmingCharacters(in: .whitespaces).lowercased(), let level = levels.firstIndex(of: set),
              level > levels.firstIndex(of: "low")! else { return effort }
        return "low"
    }

    static func quick(_ request: inout ConverseRequest, config: inout Config) {
        let room = maxTokens + HTTPProviders.thinkingHeadroom
        switch config.provider {
        case .bedrock:
            let thinking = thinking(of: config.modelId)
            request.additionalModelRequestFields = thinking.fields
            if thinking == .alwaysOn { request.inferenceConfig.maxTokens = room }
        case .anthropic:
            let settings = config.settings(for: .anthropic)
            let thinking = thinking(of: settings.model ?? "")
            request.additionalModelRequestFields = thinking.fields
            let effort = lowestEffort(settings.effort)
            config.anthropic.effort = thinking == .alwaysOn && (effort ?? "").trimmingCharacters(in: .whitespaces).isEmpty ? "low" : effort
        case .gemini:
            config.gemini.effort = lowestEffort(config.settings(for: .gemini).effort)
        case .openai:
            config.openai.effort = lowestEffort(config.settings(for: .openai).effort)
            if config.settings(for: .openai).effortToSend != nil { request.inferenceConfig.maxTokens = room }
        case .hosted, .apple:
            break
        }
    }
}

extension Converter {
    public func autocomplete(_ context: Autocomplete.Context, app: String?) async throws -> Autocomplete.Answer {
        let fast = try fastSettings(app: app)
        guard !fast.slow else { throw AppleModelError.unavailable(client.apple.availability) }
        var config = fast.config
        let route = Autocomplete.route(config)
        if route == .onDevice {
            let availability = client.apple.availability
            guard availability == .available else { throw AppleModelError.unavailable(availability) }
            config.provider = .apple
        }
        config.timeoutSeconds = Autocomplete.timeout
        let verdict = Egress.check([context.before, context.after], to: .provider, settings: config.redaction)
        let (hidden, redaction) = (verdict.sent([context.before, context.after]) ?? ["", ""], verdict.restore)
        let sent = Autocomplete.Context(before: hidden[0], after: hidden[1])
        var request = Prompt.autocompleteRequest(sent, app: app, onDevice: route == .onDevice, chinese: config.typedChinese)
        if route != .onDevice { Autocomplete.quick(&request, config: &config) }
        let body = redaction?.protect(request, sent: Prompt.autocompleteMessage(sent)) ?? request
        var text = ""
        var inputTokens: Int?, outputTokens: Int?
        for try await event in client.stream(body, config: config, loadCredentials: loadCredentials, loadKey: loadKey) {
            switch event {
            case let .textDelta(delta): text += delta
            case let .textReplaced(whole): text = whole
            case let .metadata(_, input, output): (inputTokens, outputTokens) = (input ?? inputTokens, output ?? outputTokens)
            case .messageStop: break
            }
            if Autocomplete.isEnough(text) { break }
        }
        try Task.checkCancellation()
        let restored = Autocomplete.trimmed(text, before: sent.before, after: sent.after).map { redaction?.restore($0) ?? $0 }
        let shown = restored.flatMap { AppleModel.placeholder.firstMatch(in: $0, range: NSRange(location: 0, length: ($0 as NSString).length)) == nil ? $0 : nil }
        return Autocomplete.Answer(text: shown, before: context.before, route: route,
                                   inputTokens: route == .onDevice ? nil : inputTokens, outputTokens: route == .onDevice ? nil : outputTokens)
    }

    public var onDeviceAvailability: AppleModelAvailability { client.apple.availability }

    public func prewarmOnDevice() {
        guard client.apple.availability == .available, let backend = client.apple as? any AppleGuidedBackend else { return }
        Task.detached(priority: .utility) { backend.prewarm() }
    }
}

extension AIConfig {
    static func checkAutocomplete(_ value: JSONValue, in config: Config, text: Text) -> Row? {
        let (label, path) = (text.autocompleteLabel, Key.autocomplete.path)
        guard case let .bool(on) = value else { return Row(key: path, label: label, status: .refused(text.notValid)) }
        guard on != config.autocomplete else { return nil }
        let destination = on ? Autocomplete.Words(language: text.language).destination(config) : nil
        return Row(key: path, label: label, old: text.onOff(config.autocomplete),
                   new: text.onOff(on) + (destination.map { text.tr("。", ". ") + $0 } ?? ""), status: .change, edit: .autocomplete(on))
    }

    static let autocompleteNames = [
        "autocompl", "auto compl", "续写", "續寫", "补全", "補全", "自动完成", "自動完成", "自动联想", "自動聯想", "オートコンプリート", "補完",
        "자동 완성", "자동완성", "이어 쓰기", "autovervollständig", "vervollständig", "complétion", "saisie semi",
    ]

    static let autocompleteHints = ["suggestion", "灰字", "sugerencia", "sugestão"]

    static func autocompleteAsked(_ text: String, context: AIConfigPrompt.Context) -> Bool? {
        guard autocompleteNames.contains(where: AIConfigFit.Words(text).contains), let on = switchAsked(text) else { return nil }
        let relevant = AIConfigFit.relevance([text], context: context)
        return relevant.parts.contains(.apps) || !relevant.apps.isEmpty ? nil : on
    }

    static func onlyAutocomplete(_ sentence: String, context: AIConfigPrompt.Context) -> Bool? {
        guard let on = autocompleteAsked(sentence, context: context) else { return nil }
        return AIConfigFit.relevance([sentence], context: context, ignoring: Set(autocompleteNames)).parts.isEmpty ? on : nil
    }

    static func autocompleteAnswer(_ on: Bool) -> String { #"{"changes": [{"key": "autocomplete", "value": \#(on)}]}"# }

    static func followingSentence(_ proposal: Proposal, config: Config, env: Environment) -> Proposal {
        guard let on = autocompleteAsked(env.typedText, context: AIConfigPrompt.Context(config: config, apps: env.apps)) else {
            return proposal
        }
        let asked = Change(key: .autocomplete, value: .bool(on))
        guard !proposal.changes.contains(asked) else { return proposal }
        return Proposal(changes: proposal.changes.filter { $0.key != .autocomplete } + [asked])
    }
}

extension AIConfig.Text {
    public var autocompleteLabel: String { tr("续写（Beta）", "Autocomplete (Beta)") }
}

extension PanelModel {
    public static func autocomplete(_ text: String, language: String) -> PanelModel {
        let t = InterfaceWords(language: language)
        return PanelModel(rows: [Row(label: "Tab", text: text, kind: .original, pickable: false)],
                          footer: t.tr("Tab 接受 · Esc 不要", "Tab accept · Esc dismiss"))
    }
}

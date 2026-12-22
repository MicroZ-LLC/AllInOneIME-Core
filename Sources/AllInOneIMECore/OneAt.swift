import Foundation

public enum OneAt {
    public enum Action: Equatable, Sendable {
        case command(Command)
        case value(String)
        case open(SearchResult)
        case reminder(ReminderDraft)
        case write(Command)
        case edit
        case askFront
        case insert(OneAtInsert)

        public var id: String {
            switch self {
            case let .command(command): return "command:" + command.name
            case let .value(value): return "value:" + value
            case let .open(result): return "open:" + result.path
            case let .reminder(reminder): return "reminder:" + reminder.title
            case let .write(command): return "write:" + command.name
            case .edit: return "edit"
            case .askFront: return "askFront"
            case let .insert(insert): return "insert:" + insert.text
            }
        }

        public var command: Command? {
            switch self {
            case let .command(command), let .write(command): return command
            case .value, .insert: return nil
            case .open: return .open
            case .reminder: return .reminder
            case .edit: return .improve
            case .askFront: return .question
            }
        }
    }

    public enum Unavailable: Equatable, Sendable {
        case noAI
        case passwordField
        case frontUnreadable
        case frontEmpty

        public func reason(_ t: InterfaceWords) -> String {
            switch self {
            case .noAI: return t.tr("这个 App 里不用 AI", "No AI in this app")
            case .passwordField: return t.tr("密码框里不用 AI", "No AI in a password field")
            case .frontUnreadable: return t.tr("读不到当前应用", "Can't read this app")
            case .frontEmpty: return t.tr("这个窗口里没有内容", "Nothing in this window")
            }
        }
    }

    public struct Input {
        public var text: String
        public var letters: String?
        public var selection: String?
        public var commands: [Command]
        public var named: [Command]
        public var usage: CommandUsage
        public var app: String?
        public var chat: Bool
        public var noAI: Bool
        public var mainLanguage: Language
        public var instant: (String) -> [SearchResult]
        public var files: [SearchResult]
        public var reminder: (String) -> ReminderDraft?
        public var words: (Command) -> [String]
        public var front = false
        public var pointed = false
        public var language = "en"
        public var inserts: [OneAtInsert] = []

        public init(text: String, letters: String? = nil, selection: String? = nil, commands: [Command], named: [Command] = [],
                    usage: CommandUsage = CommandUsage(), app: String? = nil, chat: Bool = false, noAI: Bool = false,
                    mainLanguage: Language = .chinese, instant: @escaping (String) -> [SearchResult] = { _ in [] },
                    files: [SearchResult] = [], reminder: @escaping (String) -> ReminderDraft? = { _ in nil },
                    words: @escaping (Command) -> [String] = { _ in [] }) {
            self.text = text
            self.letters = letters
            self.selection = selection
            self.commands = commands
            self.named = named
            self.usage = usage
            self.app = app
            self.chat = chat
            self.noAI = noAI
            self.mainLanguage = mainLanguage
            self.instant = instant
            self.files = files
            self.reminder = reminder
            self.words = words
        }
    }

    public static let openLimit = 3
    public static let ownLimit = 3

    static func builtin(_ command: Command, in builtins: ArraySlice<Command>) -> Command? {
        builtins.first { offered in command.preset.map { offered.preset == $0 } ?? (offered.name == command.name) }
    }

    public static func actions(_ input: Input) -> [Action] {
        let text = input.text.trimmingCharacters(in: .whitespaces)
        let ai = !input.noAI
        let builtins = input.commands.prefix { $0.custom == nil && $0.plugin == nil && $0.script == nil }
        func offered(_ command: Command) -> Command? { builtin(command, in: builtins) }
        var rows: [Action] = []
        var listed = Set<String>()
        func add(_ action: Action) { if listed.insert(action.id).inserted { rows.append(action) } }

        if let selection = input.selection {
            input.named.forEach { add(.command($0)) }
            if !text.isEmpty {
                if ai { add(.edit) }
                if ai, input.chat, let reply = offered(.reply) { add(.write(reply)) }
                if ai, let question = offered(.question) { add(.write(question)) }
                return pinningSettings(rows, input)
            }
            if ai, input.chat, let reply = offered(.reply) { add(.write(reply)) }
            let other = isOtherLanguage(selection, main: input.mainLanguage)
            if ai, let first = offered(other ? .translate : .improve) { add(.write(first)) }
            writingActions(input, other: other).forEach { add(.write($0)) }
            if ai, let question = offered(.question) { add(.write(question)) }
            return pinningSettings(rows, input)
        }

        guard !text.isEmpty || input.letters?.isEmpty == false else {
            let all = input.named.isEmpty ? Command.palette("", in: input.commands, usage: input.usage, app: input.app, limit: .max) : input.named
            return all.filter { ai || !$0.usesAI }.map(Action.command)
        }

        input.named.forEach { add(.command($0)) }
        for command in found(byWords: text, input) where ai || !command.usesAI { add(.command(command)) }
        var ruled = false
        if let value = Arithmetic.value(of: text) {
            add(.value(Arithmetic.format(value)))
            ruled = true
        }
        let web = SearchResult.web(text)
        if let web {
            add(.open(web))
            ruled = true
        }
        var instant: ArraySlice<SearchResult> = []
        if web == nil, Arithmetic.value(of: text) == nil {
            var known: [SearchResult] = []
            for query in [input.letters, text].compactMap({ $0 }) where !query.isEmpty {
                known += unlisted(input.instant(query), after: known)
            }
            instant = known.prefix(openLimit)
            instant.forEach { add(.open($0)) }
            if !instant.isEmpty { ruled = true }
        }
        if let reminder = input.reminder(text), reminder.due != nil, !reminder.title.isEmpty {
            add(.reminder(reminder))
            ruled = true
        }
        let other = isOtherLanguage(text, main: input.mainLanguage)
        let free = !ruled && input.named.isEmpty
        if free, ai, let ask = offered(.question) { add(.write(ask)) }
        if !free, isQuestion(text), ai, let ask = offered(.question), !input.named.contains(ask) { add(.write(ask)) }
        if !free, other, ai, let translate = offered(.translate), !input.named.contains(translate) { add(.write(translate)) }
        let named = Set(input.named.map(\.name))
        writingActions(input, other: other || free).filter { !named.contains($0.name) }.forEach { add(.write($0)) }
        if ai, let ask = offered(.question), !named.contains(ask.name) { add(.write(ask)) }
        let files = unlisted(input.files, after: Array(instant)).prefix(openLimit)
        return pinningSettings(withAskFront(withFiles(rows, files.map(Action.open)), front: input.front, pointed: input.pointed), input)
    }

    static func unlisted(_ results: [SearchResult], after listed: [SearchResult]) -> [SearchResult] {
        func same(_ a: SearchResult, _ b: SearchResult) -> Bool { a.path == b.path || a.bundleID != nil && a.bundleID == b.bundleID && a.name == b.name }
        var kept: [SearchResult] = []
        for result in results where !(listed + kept).contains(where: { same($0, result) }) { kept.append(result) }
        return kept
    }

    static func withAskFront(_ rows: [Action], front: Bool, pointed: Bool) -> [Action] {
        guard front, let ask = rows.firstIndex(of: .write(.question)) else { return rows }
        var rows = rows
        guard pointed else {
            rows.insert(.askFront, at: ask + 1)
            return rows
        }
        rows.remove(at: ask)
        return [.askFront, .write(.question)] + rows
    }

    static func askRows(pointed: Bool) -> [Action] {
        pointed ? [.askFront, .write(.question)] : [.write(.question), .askFront]
    }

    static func withFiles(_ rows: [Action], _ files: [Action]) -> [Action] {
        let files = files.filter { !rows.contains($0) }
        guard !rows.isEmpty, !files.isEmpty else { return rows }
        let ask = rows.count > 1 && rows.last == .write(.question) ? 1 : 0
        return Array(rows.dropLast(ask)) + files + rows.suffix(ask)
    }

    static func writingActions(_ input: Input, other: Bool) -> [Command] {
        let builtins = Set(input.commands.prefix { $0.custom == nil && $0.plugin == nil && $0.script == nil }.map(\.name))
        var actions: [Command] = []
        if !input.noAI {
            let presets: [PresetCommand] = other ? [.translate, .improve] : [.improve, .translate]
            actions += presets.compactMap { preset in input.commands.first { $0.preset == preset && builtins.contains($0.name) } }
        }
        let own = input.commands.enumerated().filter { _, command in
            takesText(command) && (!input.noAI || !command.usesAI) && input.usage.score(command.name) > 0
        }.map { offset, command in
            (command, here: input.usage.score(command.name, in: input.app), all: input.usage.score(command.name), offset)
        }.sorted { a, b in
            if a.here != b.here { return a.here > b.here }
            if a.all != b.all { return a.all > b.all }
            return a.3 < b.3
        }.prefix(ownLimit).map(\.0)
        actions += own
        let order = Dictionary(actions.enumerated().map { ($0.element.name, $0.offset) }, uniquingKeysWith: { first, _ in first })
        return actions.sorted { a, b in
            let (inA, inB) = (input.usage.score(a.name, in: input.app), input.usage.score(b.name, in: input.app))
            if inA != inB { return inA > inB }
            let (allA, allB) = (input.usage.score(a.name), input.usage.score(b.name))
            if allA != allB { return allA > allB }
            return order[a.name]! < order[b.name]!
        }
    }

    static func takesText(_ command: Command) -> Bool {
        if let plugin = command.plugin { return plugin.manifest.type == .prompt }
        return command.custom?.type == .prompt && command.script == nil
    }

    static func found(byWords text: String, _ input: Input) -> [Command] {
        let keywords = text.lowercased().split(whereSeparator: \.isWhitespace).map(String.init)
        guard !keywords.isEmpty, text.count <= 60 else { return [] }
        let named = Set(input.named.map(\.name))
        return input.commands.filter { command in
            guard command.custom != nil || command.plugin != nil || command.script != nil, !named.contains(command.name) else { return false }
            let words = input.words(command)
            return !words.isEmpty && keywords.allSatisfy { keyword in
                keyword.containsHan ? words.contains { $0.contains(keyword) } : words.contains { $0.hasPrefix(keyword) }
            }
        }
    }

    static func words(_ text: String) -> [String] {
        text.folding(options: [.caseInsensitive, .diacriticInsensitive], locale: nil)
            .split { !($0.isLetter || $0.isNumber) }.map(String.init)
    }

    static let chineseQuestionWords = ["吗", "呢", "什么", "怎么", "为什么", "哪", "几", "多少"]
    static let chineseNonQuestions = ["几乎", "好几", "这几", "那几", "前几", "后几", "十几", "几十", "几百", "几千", "几万",
                                      "没什么", "没有什么", "不算什么", "什么都", "什么也", "不怎么", "怎么都", "怎么也",
                                      "哪怕", "哪里哪里", "哪儿都", "哪里都", "哪都", "多少有", "或多或少"]
    static let inAFewTimes = try? NSRegularExpression(
        pattern: "(^|[\\s\\p{P}\\p{N}没不又刚已都还才再等就要会也只先经便我你他她它们咱这那])过几(个?(小时|星期|月)|[天日分秒周年])")

    static let englishQuestionWords: Set<String> = ["how", "what", "why", "when", "where", "who", "whose", "whom", "which",
                                                     "can", "could", "should", "would", "will", "is", "are", "was", "were",
                                                     "do", "does", "did"]

    public static func isQuestion(_ text: String) -> Bool {
        let text = text.trimmingCharacters(in: .whitespaces)
        if text.hasSuffix("?") || text.hasSuffix("？") { return true }
        var asking = chineseNonQuestions.reduce(text.replacingOccurrences(of: "为什么", with: "吗")) {
            $0.replacingOccurrences(of: $1, with: "，")
        }
        if let inAFewTimes {
            asking = inAFewTimes.stringByReplacingMatches(in: asking, range: NSRange(asking.startIndex..., in: asking), withTemplate: "$1，")
        }
        if chineseQuestionWords.contains(where: { asking.contains($0) }) { return true }
        let words = text.lowercased().replacingOccurrences(of: "’", with: "'").split(whereSeparator: \.isWhitespace)
        guard var first = words.first.map(String.init) else { return false }
        if first == "what", words.count > 1, ["a", "an"].contains(words[1]) { return false }
        if first.hasSuffix("n't") { first = first == "can't" ? "can" : first == "won't" ? "will" : String(first.dropLast(3)) }
        first = String(first.prefix { $0.isLetter })
        return englishQuestionWords.contains(first)
    }

    public static func mostly(_ text: String) -> Language {
        var han = 0, latinWords = 0, inWord = false
        for character in text {
            if String(character).containsHan {
                han += 1
                inWord = false
            } else if character.isLetter {
                if !inWord { latinWords += 1 }
                inWord = true
            } else {
                inWord = false
            }
        }
        if han > 0, han >= 2 * latinWords { return .chinese }
        let rest = String(String.UnicodeScalarView(text.unicodeScalars.filter { !String($0).containsHan }))
        return Language.of(rest)
    }

    static func isOtherLanguage(_ text: String, main: Language) -> Bool {
        guard text.contains(where: \.isLetter) else { return false }
        return Language.isJapanese(text) || mostly(text) != main
    }
}

public enum Arithmetic {
    public static func value(of text: String) -> Double? {
        let normalized = text.replacingOccurrences(of: "……", with: "^").unicodeScalars.map { scalar -> Character in
            if (0xFF01...0xFF5E).contains(scalar.value), let ascii = Unicode.Scalar(scalar.value - 0xFEE0) { return Character(ascii) }
            switch scalar {
            case "×": return "*"
            case "÷": return "/"
            case "−": return "-"
            case "。": return "."
            default: return Character(scalar)
            }
        }
        guard normalized.count <= 200, normalized.contains(where: \.isNumber) else { return nil }
        var parser = Parser(characters: normalized.filter { !$0.isWhitespace })
        guard let value = parser.sum(), parser.atEnd, parser.operators > 0, value.isFinite,
              !isDateOrPhoneNumber(String(normalized)) else { return nil }
        return value
    }

    static func isDateOrPhoneNumber(_ text: String) -> Bool {
        let text = text.trimmingCharacters(in: .whitespaces)
        return isDate(text) || isPhoneNumber(text)
    }

    private static func isDigits(_ part: Substring) -> Bool { !part.isEmpty && part.allSatisfy { $0.isASCII && $0.isNumber } }

    private static func isDate(_ text: String) -> Bool {
        func month(_ part: Substring) -> Bool { part.count <= 2 && Int(part).map { (1...12).contains($0) } == true }
        func day(_ part: Substring) -> Bool { part.count <= 2 && Int(part).map { (1...31).contains($0) } == true }
        for separator: Character in ["-", "/", "."] {
            let parts = text.split(separator: separator, omittingEmptySubsequences: false)
            guard parts.count == 3, parts.allSatisfy(isDigits) else { continue }
            let (a, b, c) = (parts[0], parts[1], parts[2])
            if a.count == 4, month(b), day(c) { return true }
            if c.count == 4, month(a) && day(b) || day(a) && month(b) { return true }
        }
        return false
    }

    private static func isPhoneNumber(_ text: String) -> Bool {
        let international = text.hasPrefix("+")
        let rest = international ? text.dropFirst() : Substring(text)
        guard rest.allSatisfy({ $0.isASCII && $0.isNumber || $0 == "-" || $0 == " " }) else { return false }
        let groups = rest.split(omittingEmptySubsequences: false) { $0 == "-" || $0 == " " }
        guard groups.allSatisfy(isDigits), (7...15).contains(groups.reduce(0) { $0 + $1.count }) else { return false }
        if international { return true }
        guard groups.count >= 2, let first = groups.first, let last = groups.last, last.count >= 4 else { return false }
        return first.hasPrefix("0") || first.count == 3
    }

    public static func format(_ value: Double) -> String {
        if value == value.rounded(), abs(value) < 1e15 { return String(Int64(value)) }
        var text = String(format: "%.12g", value)
        if text.contains("."), !text.contains("e") {
            while text.hasSuffix("0") { text.removeLast() }
            if text.hasSuffix(".") { text.removeLast() }
        }
        return text
    }

    private struct Parser {
        let characters: [Character]
        var at = 0
        var operators = 0

        init(characters: [Character]) { self.characters = characters }

        var atEnd: Bool { at == characters.count }
        private var next: Character? { at < characters.count ? characters[at] : nil }

        mutating func sum() -> Double? {
            guard var value = product() else { return nil }
            while let sign = next, sign == "+" || sign == "-" {
                at += 1
                operators += 1
                guard let right = product() else { return nil }
                value = sign == "+" ? value + right : value - right
            }
            return value
        }

        mutating func product() -> Double? {
            guard var value = power() else { return nil }
            while let sign = next, sign == "*" || sign == "/" {
                at += 1
                operators += 1
                guard let right = power() else { return nil }
                if sign == "/" {
                    guard right != 0 else { return nil }
                    value /= right
                } else {
                    value *= right
                }
            }
            return value
        }

        mutating func power() -> Double? {
            guard let base = unary() else { return nil }
            guard next == "^" else { return base }
            at += 1
            operators += 1
            guard let exponent = power(), abs(exponent) <= 1000 else { return nil }
            return pow(base, exponent)
        }

        mutating func unary() -> Double? {
            if next == "-" || next == "+" {
                let negative = next == "-"
                at += 1
                return unary().map { negative ? -$0 : $0 }
            }
            guard var value = atom() else { return nil }
            while next == "%" {
                at += 1
                operators += 1
                value /= 100
            }
            return value
        }

        mutating func atom() -> Double? {
            if next == "(" {
                at += 1
                guard let value = sum(), next == ")" else { return nil }
                at += 1
                return value
            }
            var digits = ""
            while let c = next, c.isASCII, c.isNumber || c == "." {
                digits.append(c)
                at += 1
            }
            guard !digits.isEmpty, digits.filter({ $0 == "." }).count <= 1, digits != "." else { return nil }
            return Double(digits)
        }
    }
}

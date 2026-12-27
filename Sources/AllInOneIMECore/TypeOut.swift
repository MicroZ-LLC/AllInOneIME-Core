import Foundation

public enum TypeOut {
    public static let slowestRate = 1.0 / 6
    public static let fastestRate = 40.0
    public static let defaultRate = 16.0

    public static func delays(
        for text: String, rate: Double, varies: Bool = false,
        random: () -> Double = { Double.random(in: 0..<1) }
    ) -> [Double] {
        let rate = min(max(rate, slowestRate), fastestRate)
        var base = 1 / rate
        var burstLeft = 0
        var previous: Character?
        return text.map { character in
            defer { previous = character }
            if varies {
                if burstLeft == 0 {
                    burstLeft = 3 + Int(random() * 6)
                    base = 1 / (rate * pow(2, 2 * random() - 1))
                }
                burstLeft -= 1
            }
            var delay = base * (0.6 + 0.8 * random())
            if let previous {
                if ".,;:!?。，、；：！？…".contains(previous) { delay *= 3 } else if previous == " " || previous == "\n" { delay *= 1.5 }
            }
            return delay
        }
    }

    public static func position(of rate: Double) -> Double {
        log(min(max(rate, slowestRate), fastestRate) / slowestRate) / log(fastestRate / slowestRate)
    }

    public static func rate(at position: Double) -> Double {
        slowestRate * pow(fastestRate / slowestRate, min(max(position, 0), 1))
    }
}

extension TypeOut {
    public enum Stroke: Equatable, Sendable {
        case type(String)
        case delete
        case correct(String)
    }

    public struct Step: Equatable, Sendable {
        public var stroke: Stroke
        public var delay: Double

        public init(_ stroke: Stroke, after delay: Double) {
            self.stroke = stroke
            self.delay = delay
        }
    }

    public struct Run: Equatable, Sendable {
        public var text: String
        public var steps: [Step]
        public var plain: [Step]
        public var isSlip: Bool { steps != plain }
    }

    public enum Slip: CaseIterable, Sendable {
        case neighbor, doubled, space, hesitation
    }

    static let slipChance = 0.035
    static let cjkSlipChance = 0.02
    static let slipGap = 12

    public static func plan(
        for text: String, rate: Double, varies: Bool = false, mistakes: Bool = false,
        keyboard: Keyboard = .qwerty,
        random: () -> Double = { Double.random(in: 0..<1) }
    ) -> [Run] {
        let characters = Array(text)
        let plain = zip(characters, delays(for: text, rate: rate, varies: varies, random: random))
            .map { Step(.type(String($0)), after: $1) }
        func single(_ i: Int) -> Run { Run(text: String(characters[i]), steps: [plain[i]], plain: [plain[i]]) }
        guard mistakes else { return characters.indices.map(single) }

        let places = SlipPlaces(characters)
        let base = 1 / min(max(rate, slowestRate), fastestRate)
        func pick<T>(_ items: [T]) -> T { items[min(Int(random() * Double(items.count)), items.count - 1)] }
        func notice() -> Double { base * (2 + 2 * random()) }
        func erase() -> Double { base * (0.35 + 0.3 * random()) }
        func again() -> Double { base * (0.8 + 0.4 * random()) }
        func typed(_ range: Range<Int>) -> [Step] { Array(plain[range]) }
        func retyped(_ range: Range<Int>) -> [Step] {
            range.map { Step(.type(String(characters[$0])), after: $0 == range.lowerBound ? again() : plain[$0].delay) }
        }
        func deletes(_ count: Int) -> [Step] { (0..<count).map { Step(.delete, after: $0 == 0 ? notice() : erase()) } }
        func run(_ range: Range<Int>, _ steps: [Step]) -> Run {
            Run(text: String(characters[range]), steps: steps, plain: Array(plain[range]))
        }

        func slip(at i: Int) -> (run: Run, length: Int)? {
            let kinds = Slip.allCases.filter { places.allows($0, at: i, keyboard: keyboard) }
            guard !characters[i - 1].isNewline else { return nil }
            guard !kinds.isEmpty,
                random() < (places.kinds[i] == .cjk ? cjkSlipChance : slipChance)
            else { return nil }
            let weighted = kinds.flatMap { kind -> [Slip] in
                switch kind {
                case .neighbor: return Array(repeating: kind, count: 5)
                case .doubled, .space: return Array(repeating: kind, count: 2)
                case .hesitation: return [kind]
                }
            }
            let character = characters[i]
            switch pick(weighted) {
            case .neighbor where places.kinds[i] == .code:
                let wrong = pick(places.wrong(for: character, keyboard: keyboard))
                return (
                    run(
                        i..<(i + 1),
                        [
                            Step(.type(String(wrong)), after: plain[i].delay),
                            Step(.correct(String(character)), after: notice()),
                        ]), 1
                )
            case .neighbor:
                let wrong = pick(keyboard.neighbors(of: character))
                var more = 0
                let wanted = Int(random() * 4)
                while more < wanted, i + 1 + more < characters.count, places.kinds[i + 1 + more] == .letter { more += 1 }
                let range = i..<(i + 1 + more)
                return (
                    run(
                        range,
                        [Step(.type(String(wrong)), after: plain[i].delay)] + typed((i + 1)..<range.upperBound)
                            + deletes(range.count) + retyped(range)), range.count
                )
            case .doubled, .space:
                let twice = Step(.type(String(character)), after: base * (0.4 + 0.3 * random()))
                return (run(i..<(i + 1), [plain[i], twice] + deletes(1)), 1)
            case .hesitation:
                let range = i..<places.wordEnd(at: i)
                return (run(range, typed(range) + deletes(range.count) + retyped(range)), range.count)
            }
        }

        var runs: [Run] = []
        var i = 0
        var quietUntil = 1
        while i < characters.count {
            if i >= quietUntil, let (run, length) = slip(at: i) {
                runs.append(run)
                i += length
                quietUntil = i + slipGap
            } else {
                runs.append(single(i))
                i += 1
            }
        }
        return runs
    }

    struct SlipPlaces {
        enum Kind: Equatable { case none, letter, space, cjk, code }
        let characters: [Character]
        private(set) var kinds: [Kind]

        static let codeCharacters = Set("/\\_=<>{}[]$#%&|~^*+`")
        static let codeLine = Set("{};=`")
        static let aroundWords = Set(".,;:!?\"'“”‘’()…")

        init(_ characters: [Character]) {
            self.characters = characters
            kinds = Array(repeating: .none, count: characters.count)
            var lines: [Range<Int>] = []
            var start = 0
            for (i, character) in characters.enumerated() where character.isNewline {
                lines.append(start..<i)
                start = i + 1
            }
            lines.append(start..<characters.count)
            var inBlock = false
            var prose: [Range<Int>] = []
            var code: [Range<Int>] = []
            for line in lines where !line.isEmpty {
                let text = String(characters[line])
                if text.trimmingCharacters(in: .whitespaces).hasPrefix("```") {
                    inBlock.toggle()
                } else if inBlock || text.hasPrefix("  ") || text.hasPrefix("\t") || text.contains(where: Self.codeLine.contains)
                    || text.contains("()")
                {
                    code.append(line)
                } else {
                    prose.append(line)
                }
            }
            if code.count * 3 >= prose.count + code.count {
                code += prose
                prose = []
            }
            for line in code { markCode(line) }
            for line in prose { mark(line) }
            for i in characters.indices where characters[i] == " " && i > 0 && i + 1 < characters.count {
                let before =
                    kinds[i - 1] == .letter
                    || (i > 1 && ",.;:!?".contains(characters[i - 1]) && kinds[i - 2] == .letter)
                if before && kinds[i + 1] == .letter { kinds[i] = .space }
            }
        }

        private mutating func mark(_ line: Range<Int>) {
            var i = line.lowerBound
            while i < line.upperBound {
                guard !characters[i].isWhitespace else { i += 1; continue }
                var end = i
                while end < line.upperBound, !characters[end].isWhitespace { end += 1 }
                let token = String(characters[i..<end])
                let address = token.contains("://") || token.lowercased().contains("www.") || token.contains("@")
                if address || token.contains(where: Self.codeCharacters.contains) {
                    markCode(i..<end)
                } else {
                    var j = i
                    while j < end {
                        var k = j + 1
                        let cjk = Self.isCJK(characters[j])
                        while k < end, Self.isCJK(characters[k]) == cjk { k += 1 }
                        if cjk {
                            for n in j..<k { kinds[n] = .cjk }
                        } else if Self.isPlainWord(characters[j..<k]) {
                            for n in j..<k where characters[n].isASCII && characters[n].isLetter { kinds[n] = .letter }
                        } else {
                            markCode(j..<k)
                        }
                        j = k
                    }
                }
                i = end
            }
        }

        private mutating func markCode(_ range: Range<Int>) {
            for n in range where characters[n].isASCII && (characters[n].isLetter || characters[n].isNumber) { kinds[n] = .code }
        }

        func wrong(for character: Character, keyboard: Keyboard) -> [Character] {
            guard let digit = character.wholeNumberValue, character.isASCII else { return keyboard.neighbors(of: character) }
            return [digit - 1, digit + 1].filter { (0...9).contains($0) }.map { Character(String($0)) }
        }

        static func isPlainWord(_ word: ArraySlice<Character>) -> Bool {
            var core = word[...]
            while let first = core.first, aroundWords.contains(first) { core = core.dropFirst() }
            while let last = core.last, aroundWords.contains(last) { core = core.dropLast() }
            guard !core.isEmpty else { return false }
            var previous: Character?
            for character in core {
                if character.isASCII && character.isLetter {
                    if character.isUppercase, let previous, previous.isLetter { return false }
                } else if "'’-".contains(character) {
                    guard let previous, previous.isLetter else { return false }
                } else {
                    return false
                }
                previous = character
            }
            return previous?.isLetter == true
        }

        static func isCJK(_ character: Character) -> Bool {
            character.unicodeScalars.contains { scalar in
                scalar.properties.isIdeographic || (0x3040...0x30FF).contains(scalar.value)
                    || (0xAC00...0xD7A3).contains(scalar.value)
            }
        }

        func wordEnd(at i: Int) -> Int {
            var end = i
            while end < kinds.count, kinds[end] == .letter || (kinds[i] == .cjk && kinds[end] == .cjk && end < i + 2) {
                end += 1
            }
            return end
        }

        func allows(_ slip: Slip, at i: Int, keyboard: Keyboard) -> Bool {
            switch slip {
            case .neighbor:
                if kinds[i] == .code { return !wrong(for: characters[i], keyboard: keyboard).isEmpty }
                return kinds[i] == .letter && !keyboard.neighbors(of: characters[i]).isEmpty
            case .doubled: return kinds[i] == .letter
            case .space: return kinds[i] == .space
            case .hesitation:
                if kinds[i] == .cjk { return i + 1 < kinds.count && kinds[i + 1] == .cjk }
                guard kinds[i] == .letter, i == 0 || !Self.joins(characters[i - 1]) else { return false }
                let end = wordEnd(at: i)
                return (2...6).contains(end - i) && (end == characters.count || !Self.joins(characters[end]))
            }
        }

        private static func joins(_ character: Character) -> Bool { character.isLetter || "'’-".contains(character) }
    }

    public struct Keyboard: Sendable {
        static let rows: [(shift: Double, keys: [UInt16])] = [
            (0, [0x0C, 0x0D, 0x0E, 0x0F, 0x11, 0x10, 0x20, 0x22, 0x1F, 0x23, 0x21, 0x1E]),
            (0.25, [0x00, 0x01, 0x02, 0x03, 0x05, 0x04, 0x26, 0x28, 0x25, 0x29, 0x27]),
            (0.75, [0x06, 0x07, 0x08, 0x09, 0x0B, 0x2D, 0x2E, 0x2B, 0x2F, 0x2C]),
        ]
        static let usKeys: [UInt16: String] = Dictionary(
            uniqueKeysWithValues: zip(
                rows.flatMap(\.keys), ["qwertyuiop[]", "asdfghjkl;'", "zxcvbnm,./"].flatMap { $0.map(String.init) }))

        private let neighbors: [Character: [Character]]

        public init(typing: (UInt16) -> String) {
            var places: [(letter: Character, row: Int, x: Double)] = []
            for (row, line) in Self.rows.enumerated() {
                for (column, key) in line.keys.enumerated() {
                    let typed = typing(key).lowercased()
                    if typed.count == 1, let letter = typed.first, letter.isLetter {
                        places.append((letter, row, Double(column) + line.shift))
                    }
                }
            }
            var neighbors: [Character: [Character]] = [:]
            for a in places {
                neighbors[a.letter] = places.filter { b in
                    b.letter != a.letter
                        && ((b.row == a.row && abs(b.x - a.x) == 1) || (abs(b.row - a.row) == 1 && abs(b.x - a.x) < 1))
                }.map(\.letter)
            }
            self.neighbors = neighbors
        }

        public static let qwerty = Keyboard { usKeys[$0] ?? "" }

        public init(layout: any KeyTranslator) {
            self.init { code in
                var state: UInt32 = 0
                return layout.translate(usage: MacKeyCodes.usage(code), [], state: &state, deadKeys: false)
            }
        }

        public func neighbors(of letter: Character) -> [Character] {
            guard let lower = String(letter).lowercased().first, let near = neighbors[lower] else { return [] }
            guard letter.isUppercase else { return near }
            return near.compactMap { String($0).uppercased().count == 1 ? String($0).uppercased().first : nil }
        }
    }
    public struct Typing: Sendable {
        public enum Edit: Equatable, Sendable {
            case type(String)
            case replace(location: Int, length: Int, with: String, replacing: String)
        }

        public private(set) var runs: [Run]
        private var run = 0
        private var step = 0
        private var plainly = false
        public private(set) var typed: [String] = []
        public private(set) var length = 0
        private var runStart = 0

        public init(_ runs: [Run]) { self.runs = runs }

        public var isDone: Bool { run >= runs.count }
        public var startsSlip: Bool { !isDone && step == 0 && !plainly && runs[run].isSlip }
        public var inSlip: Bool { !isDone && step > 0 && !plainly && runs[run].isSlip }
        public mutating func skipSlip() { if startsSlip { plainly = true } }

        public mutating func probe() -> Bool {
            guard startsSlip, case let .type(wrong)? = runs[run].steps.first?.stroke,
                let right = runs[run].text.first.map(String.init), wrong != right
            else {
                skipSlip()
                return false
            }
            let current = runs[run]
            let notice = current.steps.count > 1 ? current.steps[1].delay : current.plain[0].delay
            runs[run].steps = [current.steps[0], Step(.correct(right), after: notice)] + current.plain.dropFirst()
            return true
        }

        public var nextDelay: Double? {
            isDone ? nil : (plainly ? runs[run].plain : runs[run].steps)[step].delay
        }

        public func text(from offset: Int) -> String {
            var at = length
            var first = typed.endIndex
            while at > offset, first > typed.startIndex {
                first -= 1
                at -= typed[first].utf16.count
            }
            return typed[first...].joined()
        }

        public var rest: String {
            guard !isDone else { return "" }
            let intended = runs[run].text.map(String.init)
            return (intended[rightSoFar...] + runs[(run + 1)...].map(\.text)).joined()
        }

        private var rightSoFar: Int {
            guard !isDone else { return 0 }
            return zip(typed[runStart...], runs[run].text.map(String.init)).prefix { $0 == $1 }.count
        }

        public mutating func next() -> (edit: Edit, delay: Double)? {
            guard !isDone else { return nil }
            let steps = plainly ? runs[run].plain : runs[run].steps
            let current = steps[step]
            let edit: Edit
            switch current.stroke {
            case let .type(character):
                typed.append(character)
                length += character.utf16.count
                edit = .type(character)
            case .delete:
                edit = erase(1, putting: "")
            case let .correct(character):
                edit = erase(1, putting: character)
                typed.append(character)
                length += character.utf16.count
            }
            step += 1
            if step == steps.count { (run, step, plainly, runStart) = (run + 1, 0, false, typed.count) }
            return (edit, current.delay)
        }

        public func stop(insertingRest: Bool) -> Edit? {
            var copy = self
            let edit = copy.dropTypo()
            let rest = insertingRest ? copy.rest : ""
            guard case let .replace(location, length, with, replacing)? = edit else { return rest.isEmpty ? nil : .type(rest) }
            return .replace(location: location, length: length, with: with + rest, replacing: replacing)
        }

        public mutating func dropTypo() -> Edit? {
            guard inSlip else { return nil }
            let right = rightSoFar
            let wrong = typed.count - runStart - right
            let remainder = Array(runs[run].text.map(String.init)[right...])
            runs[run].steps = runs[run].plain
            guard wrong > 0 else {
                goOn(at: right)
                return nil
            }
            if wrong == 1, !remainder.isEmpty {
                let edit = erase(1, putting: remainder.joined())
                typed += remainder
                length += remainder.joined().utf16.count
                goOn(at: runs[run].plain.count)
                return edit
            }
            let edit = erase(wrong, putting: "")
            goOn(at: right)
            return edit
        }

        public mutating func keepTyped(adding extra: String = "") {
            guard !isDone, typed.count > runStart || !extra.isEmpty else { return }
            let current = runs[run]
            let right = rightSoFar
            let added = extra.map(String.init)
            let carriesOn = !added.isEmpty && Array(current.text.map(String.init).dropFirst(right).prefix(added.count)) == added
            typed += added
            length += extra.utf16.count
            let kept = Array(typed[runStart...])
            let rest = Array(current.plain.dropFirst(min(carriesOn ? right + added.count : kept.count, current.plain.count)))
            let steps = kept.map { Step(.type($0), after: 0) } + rest
            let text = kept.joined() + rest.compactMap { if case let .type(c) = $0.stroke { c } else { nil } }.joined()
            runs[run] = Run(text: text, steps: steps, plain: steps)
            goOn(at: kept.count)
        }

        private mutating func goOn(at step: Int) {
            (self.step, plainly) = (step, false)
            if step >= runs[run].steps.count { (run, self.step, runStart) = (run + 1, 0, typed.count) }
        }

        private mutating func erase(_ count: Int, putting text: String) -> Edit {
            let gone = typed.suffix(count).joined()
            typed.removeLast(count)
            length -= gone.utf16.count
            if text.isEmpty, let before = typed.last, !before.contains(where: \.isNewline) {
                let width = before.utf16.count
                return .replace(location: length - width, length: width + gone.utf16.count, with: before, replacing: before + gone)
            }
            return .replace(location: length, length: gone.utf16.count, with: text, replacing: gone)
        }
    }

}

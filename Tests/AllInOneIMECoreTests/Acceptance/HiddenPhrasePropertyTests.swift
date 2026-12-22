import Foundation
import Testing
@testable import AllInOneIMECore

private let vocabulary = ["Project", "Falcon", "North", "Delta", "[May]", "[10:30]", "[internal]", "[2026-12-21]"]
private let transcriptTime = "[09:47]"
private let speakerLabel = "them: "
private let seeds: [UInt64] = [11, 2_026, 90_210]
private let casesPerSeed = 1_000
private let failuresShown = 3

private struct SeededGenerator {
    var state: UInt64

    mutating func next() -> UInt64 {
        state &+= 0x9E37_79B9_7F4A_7C15
        var mixed = state
        mixed = (mixed ^ (mixed >> 30)) &* 0xBF58_476D_1CE4_E5B9
        mixed = (mixed ^ (mixed >> 27)) &* 0x94D0_49BB_1331_11EB
        return mixed ^ (mixed >> 31)
    }

    mutating func below(_ limit: Int) -> Int { Int(next() % UInt64(limit)) }
    mutating func oneIn(_ limit: Int) -> Bool { below(limit) == 0 }
    mutating func pick<Value>(_ values: [Value]) -> Value { values[below(values.count)] }
    mutating func words(_ count: Int) -> [String] { (0..<count).map { _ in pick(vocabulary) } }
}

private struct GeneratedCase {
    var seed: UInt64
    var number: Int
    var phrases: [[String]]
    var text = ""
    var timeMayStandInsideAMatch = false
    var splitOverTwoLines = false

    var settings: RedactionSettings {
        RedactionSettings(enabled: true, emails: false, phones: false, cards: false, keys: false, ips: false,
                          customWords: phrases.map { $0.joined(separator: " ") })
    }

    var description: String { "seed \(seed) case \(number), phrases \(settings.customWords), text \(text.debugDescription)" }
}

private struct CaseBuilder {
    var random: SeededGenerator
    var fillers = 0

    mutating func phrases() -> [[String]] {
        let length = 1 + random.below(4)
        var all = [random.words(length)]
        for _ in 0..<random.below(3) {
            let other = random.pick(all)
            all.append(related(to: other))
        }
        return all
    }

    mutating func related(to other: [String]) -> [String] {
        let shared = 1 + random.below(other.count)
        let room = 4 - shared
        let length = room == 0 ? 0 : 1 + random.below(room)
        let added = random.words(length)
        let start = random.below(other.count - shared + 1)
        switch random.below(5) {
        case 0: return Array(other.prefix(shared)) + added
        case 1: return added + Array(other.suffix(shared))
        case 2: return Array(other.suffix(shared)) + added
        case 3: return Array((added.prefix(1) + other[start..<start + shared] + added.dropFirst()).prefix(4))
        default:
            let unrelated = 1 + random.below(4)
            return random.words(unrelated)
        }
    }

    mutating func filler() -> String {
        fillers += 1
        return "qq\(fillers)"
    }

    mutating func written(_ words: [String]) -> [String] {
        let form = random.below(5)
        return words.map { word in
            switch form {
            case 0: return word.uppercased()
            case 1: return word.lowercased()
            case 2: return fullWidth(word)
            case 3: return random.oneIn(2) ? fullWidth(word) : word
            default: return word
            }
        }
    }

    func fullWidth(_ word: String) -> String {
        String(String.UnicodeScalarView(word.unicodeScalars.map { scalar in
            guard scalar.isASCII, scalar.properties.isAlphabetic, let wide = Unicode.Scalar(scalar.value + 0xFEE0) else { return scalar }
            return wide
        }))
    }

    mutating func spaced(_ words: [String]) -> String {
        words.enumerated().map { index, word in
            index == 0 ? word : random.pick([" ", " ", " ", "  ", "\t", "\n"]) + word
        }.joined()
    }

    mutating func overlapped(_ phrases: [[String]]) -> [String] {
        let first = random.pick(phrases)
        let joins = phrases.flatMap { second in
            (1..<max(min(first.count, second.count), 1) + 1).compactMap { shared -> [String]? in
                guard shared < second.count, first.suffix(shared).elementsEqual(second.prefix(shared)) else { return nil }
                return first + second.dropFirst(shared)
            }
        }
        return joins.isEmpty ? first : random.pick(joins)
    }

    mutating func onePhrase(_ phrases: [[String]]) -> [String] {
        let phrase = random.pick(phrases)
        return written(phrase)
    }

    mutating func joined(_ words: [String]) -> String {
        let form = written(words)
        return spaced(form)
    }

    mutating func chunk(_ phrases: [[String]], _ made: inout GeneratedCase) -> String {
        switch random.below(5) {
        case 0:
            let one = random.pick(phrases)
            let first = joined(one)
            let timed = random.oneIn(3)
            made.timeMayStandInsideAMatch = made.timeMayStandInsideAMatch || timed
            let other = random.pick(phrases)
            let second = joined(other)
            return first + (timed ? " \(transcriptTime) " : " ") + second
        case 1:
            let phrase = onePhrase(phrases)
            return (0..<2 + random.below(2)).map { _ in spaced(phrase) }.joined(separator: " ")
        case 2:
            let overlap = overlapped(phrases)
            return joined(overlap)
        default:
            let one = random.pick(phrases)
            return joined(one)
        }
    }

    mutating func splitLines(_ phrases: [[String]], _ made: inout GeneratedCase) -> String? {
        let words = onePhrase(phrases)
        guard words.count > 1 else { return nil }
        let cut = 1 + random.below(words.count - 1)
        let timed = random.oneIn(2)
        made.splitOverTwoLines = true
        made.timeMayStandInsideAMatch = made.timeMayStandInsideAMatch || timed
        return words.prefix(cut).joined(separator: " ") + "\n" + speakerLabel + (timed ? "\(transcriptTime) " : "")
            + words.dropFirst(cut).joined(separator: " ")
    }

    mutating func make(seed: UInt64, number: Int) -> GeneratedCase {
        fillers = 0
        var made = GeneratedCase(seed: seed, number: number, phrases: phrases())
        var parts = [filler()]
        let split = random.oneIn(4) ? splitLines(made.phrases, &made) : nil
        if let split { parts += [split, filler()] }
        for _ in 0..<(split == nil ? 1 + random.below(3) : random.below(2)) {
            if random.oneIn(4) { parts += [transcriptTime, filler()] }
            parts += [chunk(made.phrases, &made), filler()]
        }
        if random.oneIn(5) { parts += [transcriptTime, filler()] }
        made.text = (made.splitOverTwoLines ? speakerLabel : "") + parts.joined(separator: " ")
        return made
    }
}

@Suite
struct HiddenPhrasePropertyTests {
    private static let cases: [GeneratedCase] = seeds.flatMap { seed in
        var builder = CaseBuilder(random: SeededGenerator(state: seed))
        return (0..<casesPerSeed).map { builder.make(seed: seed, number: $0) }
    }

    private func check(_ property: (GeneratedCase, inout Redaction, String) -> String?) throws {
        var failures: [String] = []
        for made in Self.cases {
            var redaction = try #require(Redaction(made.settings))
            let sent = redaction.hide(made.text)
            if let problem = property(made, &redaction, sent) {
                failures.append("\(problem): \(made.description), sent \(sent.debugDescription)")
            }
        }
        #expect(failures.isEmpty, "\(failures.count) of \(Self.cases.count): \(failures.prefix(failuresShown).joined(separator: "\n"))")
    }

    func count(_ piece: String, in text: String) -> Int { text.components(separatedBy: piece).count - 1 }

    func withoutLabelsTimesAndSpacing(_ text: String) -> String {
        text.replacingOccurrences(of: speakerLabel, with: "").replacingOccurrences(of: transcriptTime, with: " ")
            .split(whereSeparator: \.isWhitespace).joined(separator: " ")
    }

    @Test func noCharacterOfALiteralOccurrenceGoesOut() throws {
        try check { _, _, sent in
            let rest = sent.replacing(/\[ITEM_[0-9]+\]/, with: " ").replacingOccurrences(of: transcriptTime, with: " ")
                .split(whereSeparator: \.isWhitespace)
            let leaked = rest.filter { $0 != "them:" && $0.wholeMatch(of: /qq[0-9]+/) == nil }
            return leaked.isEmpty ? nil : "went out: \(leaked)"
        }
    }

    @Test func restoreGivesTheOriginalBack() throws {
        try check { made, redaction, sent in
            let back = redaction.restore(sent)
            if made.splitOverTwoLines || made.timeMayStandInsideAMatch {
                let same = withoutLabelsTimesAndSpacing(back) == withoutLabelsTimesAndSpacing(made.text)
                    && count(transcriptTime, in: back) == count(transcriptTime, in: made.text)
                return same ? nil : "restored \(back.debugDescription)"
            }
            return Array(back.utf16) == Array(made.text.utf16) ? nil : "restored \(back.debugDescription)"
        }
    }

    @Test func hidingTwiceGivesTheSame() throws {
        try check { made, redaction, sent in
            let again = redaction.hide(made.text)
            guard again == sent else { return "a second hide gave \(again.debugDescription)" }
            guard var fresh = Redaction(made.settings) else { return "no redaction" }
            let twice = fresh.hide(sent)
            return twice == sent ? nil : "hiding what goes out gave \(twice.debugDescription)"
        }
    }

    @Test func everyTranscriptTimeStaysInWhatGoesOut() throws {
        try check { made, _, sent in
            count(transcriptTime, in: sent) == count(transcriptTime, in: made.text) ? nil : "a transcript time was lost or doubled"
        }
    }
}

private struct Value {
    var forms, heads, tails, insides: [String]
}

private let values: [[Value]] = [
    [Value(forms: ["bob.smith@example.com"], heads: ["bob", "bob.smith", "bob.smith@example"],
           tails: ["com", "example.com", "smith@example.com"], insides: ["smith", "smith@example"])],
    [Value(forms: ["202-555-0147"], heads: ["202", "202-555"], tails: ["0147", "555-0147"], insides: ["555"]),
     Value(forms: ["+1 202 555 0147"], heads: ["+1", "+1 202"], tails: ["0147", "555 0147"], insides: ["202 555"])],
    [Value(forms: ["4111 1111 1111 1111"], heads: ["4111", "4111 1111"], tails: ["1111", "1111 1111"], insides: ["1111 1111"])],
    [Value(forms: ["fake-zq7Rx-9vKp2-Lm4Tn-8bWc3"], heads: ["fake", "fake-zq7Rx"], tails: ["8bWc3", "Lm4Tn-8bWc3"],
           insides: ["9vKp2"])],
    [Value(forms: ["192.0.2.44"], heads: ["192", "192.0.2"], tails: ["44", "2.44"], insides: ["0.2"])],
]
private let neighbours = ["Project", "Falcon", "North", "Delta", "[May]", "[10:30]", "[2026-12-21]"]
private let allDetectorKinds: Set<Redaction.Kind> = [.email, .phone, .card, .key, .ip]

private struct OverlapCase {
    var name: String
    var words: [String] = []
    var text = ""
    var timeMayStandInsideAMatch = false
    var sent = "", back = "", again = "", twice = ""
    var settings: RedactionSettings { RedactionSettings(enabled: true, customWords: words) }
}

private struct OverlapBuilder {
    var random: SeededGenerator
    var fillers = 0

    mutating func filler() -> String {
        fillers += 1
        return "q" + String(fillers).map { String(UnicodeScalar(UInt8(97 + ($0.wholeNumberValue ?? 0)))) }.joined()
    }

    func written(_ text: String, wide: Bool) -> String {
        String(String.UnicodeScalarView(text.unicodeScalars.map { scalar in
            let plain = wide && scalar.isASCII && (scalar.properties.isAlphabetic || ("0"..."9").contains(scalar))
            return plain ? Unicode.Scalar(scalar.value + 0xFEE0) ?? scalar : scalar
        }))
    }

    mutating func chunk(_ value: Value, _ made: inout OverlapCase) -> String {
        let form = random.pick(value.forms), wide = random.oneIn(4)
        let first = random.pick(neighbours), second = random.pick(neighbours)
        var before: [String] = [], after: [String] = [], glued = ""
        switch random.below(9) {
        case 0: (made.words, before) = (made.words + ["\(first) \(random.pick(value.heads))"], [first])
        case 1: (made.words, after) = (made.words + ["\(random.pick(value.tails)) \(first)"], [first])
        case 2: made.words.append(random.pick(value.insides))
        case 3: (made.words, before, after) = (made.words + ["\(first) \(form) \(second)"], [first], [second])
        case 4: (made.words, glued) = (made.words + ["\(first):"], "\(first):")
        case 5: (made.words, before) = (made.words + [first], [first])
        case 6: (made.words, before) = (made.words + ["\(first) \(second)", "\(second) \(random.pick(value.heads))"], [first, second])
        case 7: (made.words, after) = (made.words + ["\(random.pick(value.tails)) \(first)", "\(first) \(second)"], [first, second])
        default: (before, after, made.words) = ([first], [second],
            made.words + ["\(first) \(random.pick(value.heads))", "\(random.pick(value.tails)) \(second)"])
        }
        var parts = before.map { written($0, wide: wide) }
        if !before.isEmpty, random.oneIn(4) {
            parts.append(transcriptTime)
            made.timeMayStandInsideAMatch = true
        }
        parts.append(written(glued + form, wide: wide))
        return (parts + after.map { written($0, wide: wide) }).joined(separator: " ")
    }

    mutating func make(seed: UInt64, number: Int) -> OverlapCase {
        fillers = 0
        var made = OverlapCase(name: "seed \(seed) case \(number)")
        var left = values.map { random.pick($0) }
        var parts = [filler()]
        while !left.isEmpty {
            if random.oneIn(6) { parts += [transcriptTime, filler()] }
            let value = left.remove(at: random.below(left.count))
            parts += [chunk(value, &made), filler()]
        }
        made.text = parts.joined(separator: " ")
        return made
    }
}

@Suite
struct HiddenPhraseOverValuePropertyTests {
    private static let cases: [OverlapCase] = [7, 1_147, 48_151].flatMap { (seed: UInt64) in
        var builder = OverlapBuilder(random: SeededGenerator(state: seed))
        return (0..<200).map { builder.make(seed: seed, number: $0) }
    }

    private static let runs: [OverlapCase] = cases.compactMap { made in
        guard var redaction = Redaction(made.settings), var fresh = Redaction(made.settings) else { return nil }
        var run = made
        run.sent = redaction.hide(made.text)
        (run.back, run.again, run.twice) = (redaction.restore(run.sent), redaction.hide(made.text), fresh.hide(run.sent))
        return run
    }

    private func check(_ problem: (OverlapCase) -> String?) {
        let failures = Self.runs.compactMap { run in
            problem(run).map { "\($0): \(run.name), \(run.words), \(run.text.debugDescription), sent \(run.sent.debugDescription)" }
        }
        #expect(Self.runs.count == Self.cases.count)
        #expect(failures.isEmpty, "\(failures.count) of \(Self.runs.count): \(failures.prefix(failuresShown).joined(separator: "\n"))")
    }

    @Test func theGeneratedPhrasesReallyOverlapValuesOfEveryKind() {
        var overlapping = 0
        var overlapped: Set<Redaction.Kind> = []
        for made in Self.cases {
            let found = Redaction.find(made.text, settings: RedactionSettings(enabled: true))
            #expect(Set(found.map(\.kind)) == allDetectorKinds, "a value is not detected: \(made.text.debugDescription)")
            let phrases = Redaction.find(made.text, settings: GeneratedCase(seed: 0, number: 0, phrases: made.words.map { [$0] }).settings).map(\.range)
            let partly = found.filter { value in
                phrases.contains {
                    NSIntersectionRange($0, value.range).length > 0 && NSUnionRange($0, value.range).length > max($0.length, value.range.length)
                }
            }
            overlapped.formUnion(partly.map(\.kind))
            if !partly.isEmpty { overlapping += 1 }
        }
        #expect(overlapping >= 300, "only \(overlapping) cases hold a phrase that overlaps a value in part")
        #expect(overlapped == allDetectorKinds, "no phrase overlaps some kind: \(overlapped)")
    }

    @Test func noCharacterOfAPhraseOrAValueGoesOut() {
        check { run in
            let rest = run.sent.replacing(/\[(EMAIL|PHONE|CARD|KEY|IP|ITEM)_[0-9]+\]/, with: " ")
                .replacingOccurrences(of: transcriptTime, with: " ").split(whereSeparator: \.isWhitespace)
            let leaked = rest.filter { $0.wholeMatch(of: /q[a-j]+/) == nil }
            return leaked.isEmpty ? nil : "went out: \(leaked)"
        }
    }

    @Test func restoreGivesTheOriginalBack() {
        let other = HiddenPhrasePropertyTests()
        check { run in
            let same = run.timeMayStandInsideAMatch
                ? other.withoutLabelsTimesAndSpacing(run.back) == other.withoutLabelsTimesAndSpacing(run.text)
                    && other.count(transcriptTime, in: run.back) == other.count(transcriptTime, in: run.text)
                : Array(run.back.utf16) == Array(run.text.utf16)
            return same ? nil : "restored \(run.back.debugDescription)" }
    }

    @Test func hidingTwiceGivesTheSame() {
        check { run in
            guard run.again == run.sent else { return "a second hide gave \(run.again.debugDescription)" }
            return run.twice == run.sent ? nil : "hiding what goes out gave \(run.twice.debugDescription)"
        }
    }

    @Test(arguments: ["Falcon bob", "North Delta Falcon bob"]) func aPhraseThatOverlapsAnAddressInPartLetsNeitherGoOut(phrase: String) throws {
        let text = "Ask \(phrase)@example.com today"
        var redaction = try #require(Redaction(RedactionSettings(enabled: true, customWords: [phrase])))
        let sent = redaction.hide(text)
        let pieces = phrase.split(separator: " ").map(String.init) + ["@", "example", "com"]
        #expect(pieces.allSatisfy { !sent.contains($0) }, "went out: \(sent)")
        #expect(redaction.restore(sent) == text)
    }
}

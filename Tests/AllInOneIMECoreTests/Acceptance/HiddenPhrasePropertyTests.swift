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

    private func count(_ piece: String, in text: String) -> Int { text.components(separatedBy: piece).count - 1 }

    private func withoutLabelsTimesAndSpacing(_ text: String) -> String {
        text.replacingOccurrences(of: speakerLabel, with: "").replacingOccurrences(of: transcriptTime, with: " ")
            .split(whereSeparator: \.isWhitespace).joined(separator: " ")
    }

    @Test
    func noCharacterOfALiteralOccurrenceGoesOut() throws {
        try check { _, _, sent in
            let rest = sent.replacing(/\[ITEM_[0-9]+\]/, with: " ").replacingOccurrences(of: transcriptTime, with: " ")
                .split(whereSeparator: \.isWhitespace)
            let leaked = rest.filter { $0 != "them:" && $0.wholeMatch(of: /qq[0-9]+/) == nil }
            return leaked.isEmpty ? nil : "went out: \(leaked)"
        }
    }

    @Test
    func restoreGivesTheOriginalBack() throws {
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

    @Test
    func hidingTwiceGivesTheSame() throws {
        try check { made, redaction, sent in
            let again = redaction.hide(made.text)
            guard again == sent else { return "a second hide gave \(again.debugDescription)" }
            guard var fresh = Redaction(made.settings) else { return "no redaction" }
            let twice = fresh.hide(sent)
            return twice == sent ? nil : "hiding what goes out gave \(twice.debugDescription)"
        }
    }

    @Test
    func everyTranscriptTimeStaysInWhatGoesOut() throws {
        try check { made, _, sent in
            count(transcriptTime, in: sent) == count(transcriptTime, in: made.text) ? nil : "a transcript time was lost or doubled"
        }
    }
}

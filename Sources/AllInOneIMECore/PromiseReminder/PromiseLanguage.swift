import Foundation

struct PromiseLanguage: Sendable {
    struct Emphasis: Sendable {
        var ending: String
        var after: [String]
    }

    var writesSpaces: Bool
    var comma: String
    var subjects: [String]
    var joiners: [String] = []
    var leadIns: [String]
    var modals: [String]
    var preludes: [String]
    var deeds: [String]
    var states: [String]
    var negations: [String]
    var questions: [String]
    var reports: [String]
    var past: [String]
    var pastEndings: [String] = []
    var describes: Character?
    var conditions: [String]
    var closingParticles: [String]
    var emphasis: Emphasis?
    var takesObjectFirst: [String] = []
    var describesObject: [String] = []
    var partsOfNoun: Set<String> = []
    var commitmentsToday: [String]?
    var doneToday: [String] = []

    static let all = [simplified, traditional, english]

    func allows(_ sentence: PromiseSentence, promiseAt index: Int) -> Bool {
        let clause = sentence.clauses[index]
        let earlier = sentence.clauses[..<index].joined(separator: comma), onwards = sentence.clauses[index...].joined(separator: comma)
        return !sentence.isQuoted(at: index) && !contains(conditions, in: earlier + comma + onwards) && !contains(reports, in: earlier)
            && !contains(questions, in: onwards) && !saysPast(clause)
            && !contains(negations, in: withoutLeadIns(clause)) && !pastEndings.contains(where: withoutParticles(clause).hasSuffix)
    }

    private func saysPast(_ clause: String) -> Bool {
        guard let describes else { return contains(past, in: clause) }
        return past.contains { word in
            clause.range(of: word, options: .backwards).map { found in
                clause[found.upperBound...].dropLast().contains(describes) == false
            } ?? false
        }
    }

    func contains(_ words: [String], in text: String) -> Bool {
        guard writesSpaces else { return words.contains(where: text.contains) }
        let spaced = " " + Self.words(Self.folded(text)).joined(separator: " ") + " "
        return words.contains { spaced.contains(" \($0) ") }
    }

    func withoutLeadIns(_ clause: String) -> String {
        withoutParticles(dropping(leadIns, from: clause))
    }

    func deed(in text: String) -> String? {
        let text = withoutLeadIns(text)
        guard let subject = longest(of: subjects, startingIn: text) else { return nil }
        let title = dropping(modals, from: trimmed(String(text.dropFirst(subject.count))))
        let deed = dropping(modals + preludes, from: title)
        guard title.count > 1, let start = longest(of: deeds, startingIn: deed) else { return nil }
        if let state = longest(of: states, startingIn: deed), state.count >= start.count { return nil }
        if !takesObjectFirst.contains(where: deed.hasPrefix), contains(describesObject, in: deed) { return nil }
        return title
    }

    func saysOnlyWho(_ text: String) -> Bool {
        let text = withoutLeadIns(text)
        guard let subject = longest(of: subjects, startingIn: text) else { return false }
        return dropping(modals, from: trimmed(String(text.dropFirst(subject.count)))).isEmpty
    }

    func timeStandsAlone(in clause: String, leaving rest: String, title: String) -> Bool {
        guard writesSpaces else {
            return clause.filter { !$0.isWhitespace }.hasSuffix(title.filter { !$0.isWhitespace })
        }
        let written = Self.words(Self.folded(clause)), left = Self.words(Self.folded(rest))
        guard !left.contains(where: { $0.hasPrefix("'") }), !written.contains(where: { $0.hasSuffix("'s") && !left.contains($0) }) else {
            return false
        }
        let before = zip(written, left).prefix { $0 == $1 }.count
        let following = zip(written.reversed(), left.reversed()).prefix { $0 == $1 }.count
        if before > 0, partsOfNoun.contains(written[before - 1]) { return false }
        guard before < written.count, partsOfNoun.contains(written[before]) else { return true }
        return written[before] == "the" && (following == 0 || left.count == before)
    }

    func commitsToday(_ clause: String) -> Bool {
        !contains(doneToday, in: clause) && (commitmentsToday.map { contains($0, in: clause) } ?? true)
    }

    func startsWithJoinedSubject(_ text: String) -> Bool {
        guard let joiner = longest(of: joiners, startingIn: text) else { return false }
        return longest(of: subjects, startingIn: trimmed(String(text.dropFirst(joiner.count)))) != nil
    }

    private func dropping(_ words: [String], from text: String) -> String {
        var text = trimmed(text)
        while let word = longest(of: words, startingIn: text) {
            if let deed = longest(of: deeds + states, startingIn: text), deed.count > word.count { break }
            text = trimmed(String(text.dropFirst(word.count)))
        }
        return text
    }

    private func withoutParticles(_ text: String) -> String {
        var text = text
        while let particle = closingParticles.first(where: text.hasSuffix) {
            text = String(text.dropLast(particle.count)).trimmingCharacters(in: .whitespaces)
        }
        guard let emphasis, text.hasSuffix(emphasis.ending), contains(emphasis.after, in: text) else { return text }
        return String(text.dropLast(emphasis.ending.count))
    }

    private func longest(of words: [String], startingIn text: String) -> String? {
        let start = Self.folded(text)
        return words.filter { word in
            guard start.hasPrefix(word) else { return false }
            guard writesSpaces, let next = start.dropFirst(word.count).first else { return true }
            return !(next.isLetter || next.isNumber || next == "'" || next == "-")
        }.max { $0.count < $1.count }
    }

    private func trimmed(_ text: String) -> String {
        String(text.drop { $0.isWhitespace || "，,、".contains($0) }).trimmingCharacters(in: .whitespaces)
    }

    private static func folded(_ text: String) -> String {
        text.lowercased().replacingOccurrences(of: "’", with: "'")
    }

    private static func words(_ text: String) -> [String] {
        text.split { !($0.isLetter || $0.isNumber || $0 == "'") }.map(String.init)
    }
}

import Foundation
import Testing
@testable import AllInOneIMECore

struct RewriteFixture: Codable, Sendable {
    struct Seed: Codable, Sendable {
        var kind: String
        var find: String
        var replace: String
        var after: String
    }

    struct Label: Codable, Sendable, Equatable {
        var kind: String
        var before: String?
        var after: String?
    }

    var id: Int
    var text: String
    var results: [String]
    var drafted: [String]
    var labels: [[Label]]
    var seeded: Seed?

    static func load() throws -> [RewriteFixture] {
        let url = try #require(Bundle.module.url(forResource: "rewrite-check", withExtension: "json", subdirectory: "Fixtures"))
        return try JSONDecoder().decode([RewriteFixture].self, from: Data(contentsOf: url))
    }

    static var hasResults: Bool { (try? load())?.contains { !$0.results.isEmpty } == true }

    func seededPair() -> (original: String, rewrite: String, seed: Seed)? {
        guard let seeded else { return nil }
        let version = results.first { $0.contains(seeded.find) } ?? text
        guard let range = version.range(of: seeded.find) else { return nil }
        return (text, version.replacingCharacters(in: range, with: seeded.replace), seeded)
    }

    static func sees(_ pair: (original: String, rewrite: String, seed: Seed)) -> Bool {
        RewriteCheck.compare(original: pair.original, rewrite: pair.rewrite).warnings.contains {
            $0.kind.rawValue == pair.seed.kind && $0.after?.contains(pair.seed.after) == true
        }
    }
}

private var isReleaseBuild: Bool {
    #if DEBUG
    false
    #else
    true
    #endif
}

struct RewriteCheckMeasurementAcceptanceTests {
    @Test func theFixtureHoldsTheSpecsThirtySentences() throws {
        let sentences = try RewriteFixture.load()
        #expect(sentences.map(\.id) == Array(1...30))
        #expect(sentences.filter { $0.seeded == nil }.map(\.id) == [8])
        #expect(sentences.allSatisfy { sentence in sentence.seeded.map { sentence.text.contains($0.find) } ?? true })
        #expect(sentences.filter { $0.seeded?.kind == "name" }.count == 4)
    }

    @Test func noSentenceWarnsAgainstItself() throws {
        for sentence in try RewriteFixture.load() {
            let result = RewriteCheck.compare(original: sentence.text, rewrite: sentence.text)
            #expect(result.warnings.isEmpty && result.changed.isEmpty, "\(sentence.id): \(result)")
            if ![8, 30].contains(sentence.id) {
                #expect(!RewriteCheck.facts(in: sentence.text).isEmpty, "\(sentence.id): no value seen in \(sentence.text)")
            }
        }
        #expect(RewriteCheck.facts(in: "十分感谢，一起吃个饭吧。").isEmpty)
    }

    @Test func aSeededChangeOfTheSentenceItselfIsSeen() throws {
        for sentence in try RewriteFixture.load() where sentence.id != 30 {
            guard var pair = sentence.seededPair(), let range = sentence.text.range(of: pair.seed.find) else { continue }
            pair.rewrite = sentence.text.replacingCharacters(in: range, with: pair.seed.replace)
            #expect(RewriteFixture.sees(pair), "\(sentence.id): \(pair.rewrite)")
        }
    }

    @Test(.enabled(if: RewriteFixture.hasResults, "no real results yet"))
    func theRealResultsMeetThePassMark() throws {
        let sentences = try RewriteFixture.load()
        var falseWarnings: [String] = [], missedOnReal: [String] = [], missedValues: [String] = [], missedNames: [String] = []
        var versions = 0, lined = 0, names = 0
        for sentence in sentences {
            #expect(sentence.labels.count == sentence.results.count, "\(sentence.id): not every version is labelled")
            for (result, labels) in zip(sentence.results, sentence.labels) {
                let found = RewriteCheck.compare(original: sentence.text, rewrite: result)
                let warnings = found.warnings.map { RewriteFixture.Label(kind: $0.kind.rawValue, before: $0.before, after: $0.after) }
                versions += 1
                if found.share <= RewriteCheck.lineShare { lined += 1 }
                falseWarnings += warnings.filter { !labels.contains($0) }.map { "\(sentence.id) \($0.kind): \(sentence.text) → \(result) \($0)" }
                missedOnReal += labels.filter { !warnings.contains($0) }.map { "\(sentence.id) \($0.kind): \(sentence.text) → \(result) \($0)" }
            }
            guard let pair = sentence.seededPair() else { continue }
            if pair.seed.kind == "name" { names += 1 }
            guard !RewriteFixture.sees(pair) else { continue }
            let line = "\(sentence.id) \(pair.seed.kind): \(pair.original) → \(pair.rewrite)"
            if pair.seed.kind == "name" { missedNames.append(line) } else { missedValues.append(line) }
        }
        print("versions \(versions), with lines \(lined)")
        for (title, list) in [("false", falseWarnings), ("missed on real", missedOnReal), ("missed seeded", missedValues),
                              ("missed seeded names", missedNames)] {
            print("\(title): \(list.count)")
            list.forEach { print("  \($0)") }
        }
        #expect(versions >= 80, "only \(versions) versions")
        #expect(falseWarnings.count <= 2)
        #expect(missedValues.count <= 1)
        #expect(missedNames.count * 4 <= names)
    }

    @Test(.enabled(if: isReleaseBuild, "timed in a release build only"))
    func aFiveHundredCharacterPairTakesUnderTenMilliseconds() {
        let original = String(String(repeating: "明天下午3点开会，跟王总说一下预算是10000元。", count: 30).prefix(500))
        let rewrite = original.replacingOccurrences(of: "说一下", with: "讲一声")
        let clock = ContinuousClock()
        let times = (0..<9).map { _ in clock.measure { _ = RewriteCheck.compare(original: original, rewrite: rewrite) } }.sorted()
        #expect(times[4] < .milliseconds(10), "\(times[4])")
    }
}

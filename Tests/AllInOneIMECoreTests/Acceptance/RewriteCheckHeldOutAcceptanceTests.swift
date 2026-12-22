import Foundation
import Testing
@testable import AllInOneIMECore

struct RewriteCheckHeldOutAcceptanceTests {
    static func load() throws -> [RewriteFixture] {
        let url = try #require(Bundle.module.url(forResource: "rewrite-check-heldout", withExtension: "json", subdirectory: "Fixtures"))
        return try JSONDecoder().decode([RewriteFixture].self, from: Data(contentsOf: url))
    }

    static func same(_ expected: String?, _ found: String?) -> Bool {
        guard let expected, let found else { return expected == nil && found == nil }
        return expected.localizedCaseInsensitiveContains(found) || found.localizedCaseInsensitiveContains(expected)
    }

    static func matches(_ label: RewriteFixture.Label, _ warning: RewriteCheck.Warning) -> Bool {
        same(label.before, warning.before) && same(label.after, warning.after)
    }

    @Test func theSetIsComplete() throws {
        let sentences = try Self.load()
        let complete = sentences.allSatisfy { sentence in
            sentence.labels.count == sentence.results.count && sentence.seeded.map { sentence.text.contains($0.find) } == true
        }
        #expect(sentences.map(\.id) == Array(1...30))
        #expect(complete)
    }

    @Test func theHeldOutResultsMeetThePassMark() throws {
        var versions = 0, falseWarnings = 0, missedOnReal = 0, missedSeeds = 0
        for sentence in try Self.load() {
            for (result, labels) in zip(sentence.results, sentence.labels) {
                let warnings = RewriteCheck.compare(original: sentence.text, rewrite: result).warnings
                versions += 1
                falseWarnings += warnings.filter { warning in !labels.contains { Self.matches($0, warning) } }.count
                missedOnReal += labels.filter { label in !warnings.contains { Self.matches(label, $0) } }.count
            }
            let pair = try #require(sentence.seededPair())
            let unseeded = pair.rewrite.replacingOccurrences(of: pair.seed.replace, with: pair.seed.find)
            let before = RewriteCheck.compare(original: pair.original, rewrite: unseeded).warnings
            let seen = RewriteCheck.compare(original: pair.original, rewrite: pair.rewrite).warnings.contains { warning in
                guard let after = warning.after else { return false }
                return Self.same(pair.seed.after, after) && !before.contains { $0.before == warning.before && $0.after == after }
            }
            if !seen { missedSeeds += 1 }
        }
        print("held out: versions \(versions), false \(falseWarnings), missed on real \(missedOnReal), missed seeded \(missedSeeds)")
        #expect(versions >= 80)
        #expect(falseWarnings <= 2)
        #expect(missedSeeds <= 1)
    }
}

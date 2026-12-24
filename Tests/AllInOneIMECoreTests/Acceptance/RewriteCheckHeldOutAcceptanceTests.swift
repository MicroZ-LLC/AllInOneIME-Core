import Foundation
import Testing
@testable import AllInOneIMECore

struct RewriteCheckHeldOutAcceptanceTests {
    static let regressionSet = "rewrite-check-heldout"
    static let heldOutSet = "rewrite-check-heldout-2"

    static func load(_ set: String) throws -> [RewriteFixture] {
        let url = try #require(Bundle.module.url(forResource: set, withExtension: "json", subdirectory: "Fixtures"))
        return try JSONDecoder().decode([RewriteFixture].self, from: Data(contentsOf: url))
    }

    static func same(_ expected: String?, _ found: String?) -> Bool {
        guard let expected, let found else { return expected == nil && found == nil }
        return expected.localizedCaseInsensitiveContains(found) || found.localizedCaseInsensitiveContains(expected)
    }

    static func matches(_ label: RewriteFixture.Label, _ warning: RewriteCheck.Warning) -> Bool {
        same(label.before, warning.before) && same(label.after, warning.after)
    }

    static func joins(_ before: RewriteFixture.Label, _ after: RewriteFixture.Label, _ warning: RewriteCheck.Warning) -> Bool {
        warning.before != nil && warning.after != nil && before.after == nil && after.before == nil
            && same(before.before, warning.before) && same(after.after, warning.after)
    }

    static func found(_ labels: [RewriteFixture.Label], by warning: RewriteCheck.Warning) -> [RewriteFixture.Label] {
        let single = labels.filter { matches($0, warning) }
        let joined = labels.flatMap { before in
            labels.filter { joins(before, $0, warning) }.flatMap { [before, $0] }
        }
        return single + joined
    }

    @Test(arguments: [regressionSet, heldOutSet])
    func theSetIsComplete(_ set: String) throws {
        let sentences = try Self.load(set)
        let complete = sentences.allSatisfy { sentence in
            sentence.labels.count == sentence.results.count && sentence.seeded.map { sentence.text.contains($0.find) } == true
        }
        #expect(sentences.map(\.id) == Array(1...30))
        #expect(complete)
    }

    @Test func theFirstSetStaysWithinTheLimits() throws {
        try Self.measure(Self.regressionSet, "regression")
    }

    @Test func theHeldOutResultsMeetThePassMark() throws {
        try Self.measure(Self.heldOutSet, "held out")
    }

    static func measure(_ set: String, _ title: String) throws {
        var versions = 0, falseWarnings = 0, missedOnReal = 0, missedSeeds = 0
        for sentence in try load(set) {
            for (result, labels) in zip(sentence.results, sentence.labels) {
                let warnings = RewriteCheck.compare(original: sentence.text, rewrite: result).warnings
                versions += 1
                falseWarnings += warnings.filter { found(labels, by: $0).isEmpty }.count
                missedOnReal += labels.filter { label in !warnings.contains { found(labels, by: $0).contains(label) } }.count
            }
            let pair = try #require(sentence.seededPair())
            let unseeded = pair.rewrite.replacingOccurrences(of: pair.seed.replace, with: pair.seed.find)
            let before = RewriteCheck.compare(original: pair.original, rewrite: unseeded).warnings
            let seen = RewriteCheck.compare(original: pair.original, rewrite: pair.rewrite).warnings.contains { warning in
                guard let after = warning.after else { return false }
                return same(pair.seed.after, after) && !before.contains { $0.before == warning.before && $0.after == after }
            }
            if !seen { missedSeeds += 1 }
        }
        print("\(title): versions \(versions), false \(falseWarnings), missed on real \(missedOnReal), missed seeded \(missedSeeds)")
        #expect(versions >= 80)
        #expect(falseWarnings <= 2)
        #expect(missedSeeds <= 1)
    }
}

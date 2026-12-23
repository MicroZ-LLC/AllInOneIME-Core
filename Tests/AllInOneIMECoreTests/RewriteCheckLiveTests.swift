import Foundation
import Testing
@testable import AllInOneIMECore

@Suite(.enabled(if: ProcessInfo.processInfo.environment["ALLINONEIME_REWRITE_LIVE"] == "1"))
struct RewriteCheckLiveTests {
    @Test func recordImprovesRealResultsIntoTheFixture() async throws {
        let converter = Converter(loadConfig: {
            var config = try Config.load()
            config.presetCommands = [:]
            return config
        }, loadJargon: { _ in [] })
        var sentences = try RewriteFixture.load()
        for index in sentences.indices {
            var final: ConversionResult?
            for try await update in converter.generate(.improve, input: sentences[index].text, fresh: true) where update.isFinal {
                final = update.result
            }
            sentences[index].results = AIDrafts.versions(try #require(final, "\(sentences[index].id): no answer"))
            sentences[index].labels = []
        }
        let fixture = URL(fileURLWithPath: #filePath).deletingLastPathComponent().appendingPathComponent("Fixtures/rewrite-check.json")
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys, .withoutEscapingSlashes]
        try encoder.encode(sentences).write(to: fixture)
    }
}

import Foundation
import Testing
@testable import AllInOneIMECore

@Suite struct ScriptAnswerTests {
    func problem(_ text: String) -> String? {
        do {
            _ = try ScriptAnswer.read(text, typesLatin: true)
            return nil
        } catch { return (error as? ScriptAnswer.Problem)?.reason ?? "\(error)" }
    }

    @Test func aGoodAnswerIsRead() throws {
        guard case let .draft(draft) = try ScriptAnswer.read(MadeScript.answer("return input;"), typesLatin: false) else {
            Issue.record("no draft")
            return
        }
        #expect(draft.manifest.ascii == false)
        #expect(draft.manifest.version == "1.0.0")
        #expect(draft.manifest.summary == LocalizedText(en: "Shout", zh: "大写"))
        #expect(draft.manifest.problem(appVersion: "0.8.1") == nil)
        #expect(draft.source == "function run(input, context) { return input; }\n")
    }

    @Test(arguments: [
        ("Sure!", "JSON object"),
        (#"{"cannot": " "}"#, "say why"),
        (MadeScript.answer("return input;").replacingOccurrences(of: "Shout", with: "Sh\u{202E}out"), "title must"),
        (MadeScript.answer("return input;", extra: #", "host": []"#), "host"),
        (MadeScript.answer("return input;", name: "My Tool"), "name must"),
        (MadeScript.answer("return fetch('https://a.example.com').text;"), "hosts is empty"),
        (MadeScript.answer("return input;", hosts: #"["a.example.com"]"#), "never calls fetch"),
        (String(MadeScript.answer("return input;").dropLast(3)), "no complete"),
    ])
    func aBadAnswerSaysWhy(_ answer: String, _ reason: String) throws {
        #expect(try #require(problem(answer)).contains(reason))
    }

    @Test func aLongScriptIsSentBack() throws {
        let long = MadeScript.answer("return '" + String(repeating: "x", count: ScriptAnswer.longestSource) + "';")
        #expect(try #require(problem(long)).contains("longer than"))
    }

    @Test(arguments: ["localhost", "192.168.1.1", "printer.local", "https://a.com", "a.com/x", "a.com:80", "*.a.com", "A.com", "-a.com", "127.0.0.0x1", ""])
    func onlyPublicHostNamesAreTaken(_ host: String) { #expect(!ScriptAnswer.isPublicHost(host)) }

    @Test func anUnknownIconIsLeftOut() throws {
        let answer = MadeScript.answer("return input;").replacingOccurrences(of: "\"textformat\"", with: "\"no.such.icon\"")
        guard case let .draft(draft) = try ScriptAnswer.read(answer, typesLatin: true) else { return }
        #expect(draft.manifest.icon == nil)
    }

    @Test func theLongestRequestsFitTheCloudsLimit() {
        let longest = String(repeating: "字", count: ScriptIdea.longestText)
        let idea = ScriptIdea(wish: longest, typed: longest, wanted: longest)
        var manifest = PluginManifest(
            name: String(repeating: "a", count: 24), version: "1.0.0", type: .script,
            summary: LocalizedText(en: String(repeating: "a", count: 60), zh: String(repeating: "字", count: 60)),
            hosts: Array(repeating: String(repeating: "a", count: 60) + ".example.com", count: 3))
        manifest.icon = "thermometer"
        let draft = ScriptDraft(manifest: manifest, source: String(repeating: "x", count: ScriptAnswer.longestSource))
        let base = [ScriptPrompt.system, Redaction.note, ScriptPrompt.first(idea), ScriptPrompt.text(of: draft)]
        let long = ScriptPrompt.clipped(String(repeating: "👨‍👩‍👧‍👦", count: 4000), hiding: AIConfig.keysOnly)
        let half = String(repeating: "字", count: ScriptCheck.longestTogether / 24)
        let checks = Array(repeating: ScriptCheck(typed: half, wanted: half), count: ScriptCheck.most)
        #expect(ScriptCheck.problem(checks) == nil)
        let quarter = ScriptPrompt.clipped(String(repeating: "字", count: 4000), to: ScriptPrompt.longestFeedback / 4, hiding: AIConfig.keysOnly)
        let misses = checks.prefix(ScriptPrompt.mostMisses).map { ScriptMaker.Miss(check: $0, got: quarter) }
        let rest = ScriptPrompt.held(Array(checks.dropFirst(misses.count)))
        let asked = ScriptPrompt.again(ScriptPrompt.change(longest, checks: checks), longest)
        let one = ScriptPrompt.mismatch([.init(check: .init(typed: longest, wanted: longest), got: long)])
        for more in [[asked], [one], [longest, rest, ScriptPrompt.mismatch(misses)], [longest, ScriptPrompt.held(checks), ScriptPrompt.fix(long)]] {
            #expect((base + more).map(\.utf16.count).reduce(0, +) < 12_000)
        }
    }
}

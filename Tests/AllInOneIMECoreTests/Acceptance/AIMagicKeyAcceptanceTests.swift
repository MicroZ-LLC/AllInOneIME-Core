import Foundation
import Testing
@testable import AllInOneIMECore

struct AIMagicKeyAcceptanceTests {
    static let ten = MagicKeyRowAcceptanceTests.choosable
    static let refused = MagicKeyRowAcceptanceTests.refused + ["|"]
    static let sentences: [(sentence: String, symbol: String, chinese: Bool)] = [
        ("把魔法键换成 #", "#", true), ("use ~ as the magic key", "~", false),
    ]

    @Test func theOwnersSentencesGiveAPreviewRowOldToNew() async throws {
        for (sentence, symbol, chinese) in Self.sentences {
            let config = AIC.base
            #expect(config.commandTrigger == "@")
            let apple = AICAppleStub([AIC.answer([("commandTrigger", symbol)])])
            let answer = try await AIC.service(apple).ask(sentence, context: AIC.context(config))
            let env = AIC.env(chinese: chinese, typed: sentence)
            let proposal = try AIConfig.parse(answer.text)
            guard case let .success(preview) = AIConfig.preview(proposal, config: config, environment: env) else {
                let result = AIConfig.preview(proposal, config: config, environment: env)
                Issue.record("\(sentence): no preview (\(result)): \(Self.line(answer.text, config: config, env: env) ?? "")")
                continue
            }
            #expect(preview.rows.count == 1 && preview.edits.count == 1, "\(sentence): \(preview.rows)")
            let row = try #require(preview.rows.first)
            #expect(row.status == .change && row.key == "commandTrigger", "\(sentence): \(row)")
            #expect(row.old == "@" && row.new == symbol, "\(sentence): \(row.old ?? "-") → \(row.new ?? "-")")
            #expect(row.label == (chinese ? "魔法键" : "Magic key"), "\(sentence): labelled \(row.label)")
            #expect(row.text(language: env.language) == (chinese ? "魔法键：@ → #" : "Magic key: @ → ~"),
                    "\(sentence): shown as \(row.text(language: env.language))")
        }
    }

    @Test func eachOfTheTenIsPreviewedAndApplied() throws {
        for chinese in [false, true] {
            let env = AIC.env(chinese: chinese)
            for symbol in Self.ten {
                for before in ["@", symbol == "~" ? "#" : "~", "|"] where before != symbol {
                    let what = "\(chinese ? "zh" : "en"): \(before) → \(symbol)"
                    var config = AIC.base
                    config.commandTrigger = before
                    guard case let .success(preview) = try AIC.preview([("commandTrigger", symbol)], config: config, env: env) else {
                        Issue.record("\(what): no preview: \(Self.line(AIC.answer([("commandTrigger", symbol)]), config: config, env: env) ?? "")")
                        continue
                    }
                    #expect(preview.rows.count == 1 && preview.edits.count == 1 && preview.rows.allSatisfy { $0.status == .change },
                            "\(what): \(preview.rows)")
                    #expect(preview.rows.first?.old == before && preview.rows.first?.new == symbol, "\(what): \(preview.rows)")
                    var applied = config
                    AIConfig.apply(preview.edits, to: &applied)
                    var expected = config
                    expected.commandTrigger = symbol
                    #expect(applied.commandTrigger == symbol, "\(what): applied as \(applied.commandTrigger)")
                    #expect(applied == expected, "\(what): something else changed")
                }
            }
        }
    }

    @Test func everythingElseIsRefusedWithTheTenInOneLine() throws {
        for chinese in [false, true] {
            let env = AIC.env(chinese: chinese)
            var config = AIC.base
            config.commandTrigger = "$"
            for value in Self.refused {
                let what = "\(chinese ? "zh" : "en"): \(String(reflecting: value))"
                let proposal = try AIConfig.parse(AIC.answer([("commandTrigger", value)]))
                let result = AIConfig.preview(proposal, config: config, environment: env)
                #expect(result == .failure(.notAllowed), "\(what): \(result)")
                let rows = AIConfig.check(proposal, config: config, environment: env).rows
                #expect(rows.count == 1 && rows.allSatisfy { $0.isRefused && $0.edit == nil }, "\(what): \(rows)")
                let line = AIConfig.failureLine(.notAllowed, proposal: proposal, config: config, environment: env)
                let listed = MagicKeyRowAcceptanceTests.listedSymbols(line)
                #expect(listed.count == 10 && Set(listed) == Set(Self.ten), "\(what): lists \(listed) in \(line)")
                #expect(!line.contains("\n"), "\(what): more than one line: \(line)")
                let words = value.isEmpty ? line : line.replacingOccurrences(of: value, with: "")
                #expect(Self.hasHan(words) == chinese, "\(what): \(line)")
                #expect(chinese ? line.contains("魔法键") : line.lowercased().contains("magic key"), "\(what): \(line)")
            }
        }
    }

    @Test func aRefusedMagicKeyBesideAnotherChangeIsRefusedInItsRow() throws {
        for chinese in [false, true] {
            let env = AIC.env(chinese: chinese)
            for value in ["|", "(", "a", "＠", "##", ""] {
                let what = "\(chinese ? "zh" : "en"): \(String(reflecting: value))"
                let changes: [(String, Any)] = [("commandTrigger", value), ("candidateLayout", "vertical")]
                let preview = try #require(try? AIC.preview(changes, env: env).get(), "\(what): no preview")
                #expect(preview.edits == [.candidateLayout(.vertical)], "\(what): \(preview.edits)")
                let row = try #require(preview.rows.first { $0.key == "commandTrigger" }, "\(what): no row: \(preview.rows)")
                #expect(row.isRefused && row.edit == nil, "\(what): \(row)")
                let listed = MagicKeyRowAcceptanceTests.listedSymbols(row.text(language: env.language))
                #expect(listed.count == 10 && Set(listed) == Set(Self.ten), "\(what): lists \(listed) in \(row.text(language: env.language))")
                var config = AIC.base
                AIConfig.apply(preview.edits, to: &config)
                #expect(config.commandTrigger == AIC.base.commandTrigger && config.candidateLayout == .vertical, "\(what)")
            }
        }
    }

    @Test func applyingSetsItAtOnceAndUndoPutsTheOldOneBack() throws {
        let now = Date(timeIntervalSince1970: 1_800_000_000)
        for (before, symbol) in [("@", "#"), ("|", "!"), ("^", "+"), ("+", "@")] {
            for alsoLayout in [false, true] {
                let what = "\(before) → \(symbol)\(alsoLayout ? " with the layout" : "")"
                var config = AIC.base
                config.commandTrigger = before
                let changes: [(String, Any)] = [("commandTrigger", symbol)] + (alsoLayout ? [("candidateLayout", "vertical")] : [])
                guard case let .success(preview) = try AIC.preview(changes, config: config) else {
                    Issue.record("\(what): no preview: \(Self.line(AIC.answer(changes), config: config, env: AIC.env()) ?? "")")
                    continue
                }
                #expect(preview.edits.count == changes.count, "\(what): \(preview.rows)")
                var expected = config
                expected.commandTrigger = symbol
                if alsoLayout { expected.candidateLayout = .vertical }

                var applied = config
                let undo = AIConfig.apply(preview.edits, to: &applied)
                #expect(applied == expected, "\(what): applied as \(applied.commandTrigger)")
                AIConfig.apply(undo, to: &applied)
                #expect(applied == config, "\(what): undone as \(applied.commandTrigger)")

                let url = try AIC.tempConfig(config)
                defer { try? FileManager.default.removeItem(at: url.deletingLastPathComponent()) }
                let done = try AIConfig.applying(preview.edits, at: url, now: now)
                let written = try Config.load(from: url)
                #expect(written.commandTrigger == symbol, "\(what): the file has \(written.commandTrigger)")
                #expect(SettingsStore(configURL: url).config.commandTrigger == symbol, "\(what): Settings reads it otherwise")
                #expect(try written == AIC.roundTrip(expected), "\(what): the file differs otherwise")
                let report = try #require(try AIConfig.undoing(done, at: url, now: now), "\(what): nothing to undo")
                #expect(report.undone == changes.count && report.skipped.isEmpty, "\(what): \(report)")
                let undone = try Config.load(from: url)
                #expect(undone.commandTrigger == before, "\(what): undone as \(undone.commandTrigger)")
                #expect(try undone == AIC.roundTrip(config), "\(what): undo left the file otherwise")
            }
        }
    }

    @Test func settingItToWhatItIsIsAlreadySet() throws {
        for chinese in [false, true] {
            for symbol in Self.ten {
                let sentence = chinese ? "把魔法键换成 \(symbol)" : "use \(symbol) as the magic key"
                let env = AIC.env(chinese: chinese, typed: sentence)
                var config = AIC.base
                config.commandTrigger = symbol
                let result = try AIC.preview([("commandTrigger", symbol)], config: config, env: env)
                #expect(result == .failure(.alreadySet), "\(sentence): \(result)")
                let line = Self.line(AIC.answer([("commandTrigger", symbol)]), config: config, env: env)
                #expect(line == (chinese ? "已经是这样设置的了" : "Already set that way"), "\(sentence): \(line ?? "previewed")")
            }
        }
    }

    @Test func aValueThatIsNotAStringIsNeverApplied() throws {
        var config = AIC.base
        config.commandTrigger = "%"
        let values: [Any] = [35, 1, 0, 1.5, -1, true, false, ["#"], ["~", "!"], [String](), NSNull(), ["symbol": "#"]]
        for chinese in [false, true] {
            let env = AIC.env(chinese: chinese)
            let control = try AIC.preview([("commandTrigger", "#")], config: config, env: env)
            #expect((try? control.get())?.edits.count == 1, "the string \"#\" isn't applied: \(control)")
            for value in values {
                let what = "\(chinese ? "zh" : "en"): \(String(describing: value))"
                switch try AIC.preview([("commandTrigger", value)], config: config, env: env) {
                case let .success(preview):
                    Issue.record("\(what): previewed: \(preview.rows)")
                case let .failure(failure):
                    #expect(failure == .notAllowed || failure == .notUnderstood, "\(what): \(failure)")
                }
                let rows = AIConfig.check(try AIConfig.parse(AIC.answer([("commandTrigger", value)])), config: config, environment: env).rows
                #expect(rows.allSatisfy { $0.edit == nil }, "\(what): \(rows)")
            }
        }
    }

    @Test func theRequestNamesTheMagicKeyTheTenAndItsValue() throws {
        for current in ["^", "@", "|"] {
            var config = AIC.base
            config.commandTrigger = current
            let system = AIConfigPrompt.request("use # as the magic key", context: AIC.context(config)).system.map(\.text).joined()
            let line = try #require(system.split(separator: "\n").map(String.init).first { $0.hasPrefix("- commandTrigger:") },
                                    "now \(current): no line for commandTrigger among the settings")
            for symbol in Self.ten { #expect(line.contains(symbol), "now \(current): \(symbol) isn't offered: \(line)") }
            #expect(line.contains("now \"\(current)\"") || line.contains("now \(current)"), "now \(current): not shown: \(line)")
            if current != "|" { #expect(!line.contains("|"), "| is offered: \(line)") }
        }
    }

    @Test func theOnDeviceModelIsOfferedTheMagicKeyWithTheTen() async throws {
        for (sentence, symbol, _) in Self.sentences {
            let apple = AICAppleStub([AIC.answer([("commandTrigger", symbol)])])
            _ = try await AIC.service(apple).ask(sentence, context: AIC.context(AIC.base))
            let call = try #require(apple.calls.first, "\(sentence): the on-device model wasn't asked")
            let schema = try #require(call.schema, "\(sentence): no schema")
            let values = Self.valueSchemas(for: "commandTrigger", in: schema)
            #expect(values.count == 1, "\(sentence): commandTrigger offered \(values.count) times")
            for value in values {
                guard case let .strings(_, symbols) = value else {
                    Issue.record("\(sentence): its value isn't one of the ten: \(value)")
                    continue
                }
                #expect(symbols.count == 10 && Set(symbols) == Set(Self.ten), "\(sentence): offers \(symbols)")
            }
            #expect(call.request.instructions.contains("commandTrigger"), "\(sentence): the instructions don't name it")
        }
    }

    static func line(_ answer: String, config: Config, env: AIConfig.Environment) -> String? {
        MagicKeyRowAcceptanceTests.requestRefusal(answer, config: config, env: env)
    }

    static func hasHan(_ text: String) -> Bool { text.range(of: #"\p{Han}"#, options: .regularExpression) != nil }

    static func valueSchemas(for key: String, in schema: GuidedSchema) -> [GuidedSchema] {
        switch schema {
        case let .object(_, properties):
            var found: [GuidedSchema] = []
            if case let .strings(_, keys)? = properties.first(where: { $0.name == "key" })?.schema, keys.contains(key),
               let value = properties.first(where: { $0.name == "value" })?.schema {
                found.append(value)
            }
            return found + properties.flatMap { valueSchemas(for: key, in: $0.schema) }
        case let .choice(_, choices):
            return choices.flatMap { valueSchemas(for: key, in: $0) }
        case let .array(item, _, _), let .optional(item):
            return valueSchemas(for: key, in: item)
        case .strings, .string, .bool, .number:
            return []
        }
    }
}

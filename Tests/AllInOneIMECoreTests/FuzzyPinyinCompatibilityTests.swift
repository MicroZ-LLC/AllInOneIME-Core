import AllInOneIMETestSupport
import Foundation
import Testing
@testable import AllInOneIMECore

struct FuzzyPinyinCompatibilityTests {
    let root = TestScratch.temporary("fuzzy-compatibility-\(UUID().uuidString)")
    var user: URL { root.appendingPathComponent("Rime") }
    var schema: URL { root.appendingPathComponent("rime_ice.schema.yaml") }
    var patch: URL { user.appendingPathComponent(FuzzyPinyin.fileName) }
    var store: PersonalDictionaryStore { PersonalDictionaryStore(userDirectory: user, schema: schema) }

    init() throws {
        try FileManager.default.createDirectory(at: user, withIntermediateDirectories: true)
        try "schema:\n  schema_id: rime_ice\nspeller:\n  algebra:\n    - derive/^([nl])ue$/$1ve/\ntranslator:\n  dictionary: rime_ice\n"
            .write(to: schema, atomically: true, encoding: .utf8)
        try "---\nname: rime_ice\nversion: \"1\"\nsort: by_weight\n...\n你好\tni hao\t1000\n"
            .write(to: root.appendingPathComponent("rime_ice.dict.yaml"), atomically: true, encoding: .utf8)
    }

    func importOne(fuzzy: [String] = []) throws -> PersonalDictionary {
        let file = root.appendingPathComponent("team.dict.yaml")
        try "---\nname: team\nversion: \"1\"\n...\n霁鸢星槎\tji yuan xing cha\n".write(to: file, atomically: true, encoding: .utf8)
        return try store.importDictionary(from: file, fuzzyPinyin: fuzzy)
    }

    static func apply066(_ ids: [String], schema schemaURL: URL, userDir: URL) throws -> FuzzyPinyin.Outcome {
        let marker = "# Written by AllInOneIME: fuzzy pinyin (Settings → Input). Edits here are replaced."
        let file = userDir.appendingPathComponent(FuzzyPinyin.fileName)
        let existing = try? String(contentsOf: file, encoding: .utf8)
        if let existing, !existing.hasPrefix(marker) { return ids.isEmpty ? .unchanged : .userFile }
        let schema = (try? String(contentsOf: schemaURL, encoding: .utf8)) ?? ""
        guard let wanted = FuzzyPinyin.patch(ids, schema: schema) else {
            guard existing != nil else { return .unchanged }
            try FileManager.default.removeItem(at: file)
            return .removed
        }
        guard wanted != existing else { return .unchanged }
        try FileManager.default.createDirectory(at: userDir, withIntermediateDirectories: true)
        try wanted.write(to: file, atomically: true, encoding: .utf8)
        return .written
    }

    @Test(arguments: [true, false])
    func aLinkIsTheUsersOwn(_ dangling: Bool) throws {
        defer { try? FileManager.default.removeItem(at: root) }
        let mine = root.appendingPathComponent("my-rime_ice.custom.yaml")
        if !dangling { try "patch:\n  menu/page_size: 9\n".write(to: mine, atomically: true, encoding: .utf8) }
        try FileManager.default.createSymbolicLink(at: patch, withDestinationURL: mine)
        #expect(try FuzzyPinyin.apply(["n-l"], schema: schema, userDir: user) == .userFile)
        #expect(try FuzzyPinyin.apply([], schema: schema, userDir: user) == .unchanged)
        do {
            _ = try importOne()
            Issue.record("an import over a link was taken")
        } catch PersonalDictionaryError.userFile {
        } catch {
            Issue.record("refused with \(error), not as the user's own file")
        }
        #expect(try FileManager.default.destinationOfSymbolicLink(atPath: patch.path) == mine.path)
        #expect(try store.list().isEmpty)
    }

    @Test func theUsersOwnFileComesBeforeTheManifest() throws {
        defer { try? FileManager.default.removeItem(at: root) }
        _ = try importOne()
        try "not a manifest".write(to: user.appendingPathComponent("allinoneime_personal/manifest.json"), atomically: true, encoding: .utf8)
        try "patch:\n  menu/page_size: 9\n".write(to: patch, atomically: true, encoding: .utf8)
        #expect(try FuzzyPinyin.apply(["n-l"], schema: schema, userDir: user) == .userFile)
        #expect(try FuzzyPinyin.apply([], schema: schema, userDir: user) == .unchanged)
        #expect(try String(contentsOf: patch, encoding: .utf8) == "patch:\n  menu/page_size: 9\n")
        try FileManager.default.removeItem(at: user.appendingPathComponent("allinoneime_personal"))
        _ = try FileManager.default.removeItem(at: patch)
        _ = try importOne()
        try "patch:\n  menu/page_size: 9\n".write(to: patch, atomically: true, encoding: .utf8)
        #expect(try FuzzyPinyin.apply([], schema: schema, userDir: user) == .userFile)
    }

    @Test(arguments: [[], ["n-l"]])
    func zeroSixSixTakesThePatchAsItsOwn(_ fuzzy: [String]) throws {
        defer { try? FileManager.default.removeItem(at: root) }
        let team = try importOne(fuzzy: fuzzy)
        #expect(try String(contentsOf: patch, encoding: .utf8).contains("translator/dictionary: allinoneime_personal"))
        let started = try Self.apply066(fuzzy, schema: schema, userDir: user)
        #expect(started != .userFile && started != .unchanged)
        #expect(try Self.apply066(["n-l", "z-zh"], schema: schema, userDir: user) == .written)
        #expect(try String(contentsOf: patch, encoding: .utf8) == FuzzyPinyin.patch(["n-l", "z-zh"], schema: String(contentsOf: schema, encoding: .utf8)))
        #expect(try Self.apply066([], schema: schema, userDir: user) == .removed)
        #expect(try Self.apply066(["z-zh"], schema: schema, userDir: user) == .written)
        #expect(try store.applyFuzzyPinyin(["z-zh"]) == .written)
        let text = try String(contentsOf: patch, encoding: .utf8)
        #expect(text.contains("translator/dictionary: allinoneime_personal") && text.contains("derive/^zh/z/"))
        #expect(try store.list() == [team])
        #expect(try store.applyFuzzyPinyin(["z-zh"]) == .unchanged)
    }

    @Test func theFirstBuildsPatchIsStillThisAppsOwn() throws {
        defer { try? FileManager.default.removeItem(at: root) }
        _ = try importOne()
        let early = "# Written by AllInOneIME: personal dictionaries and fuzzy pinyin (Settings → Input). Edits here are replaced.\n"
            + "patch:\n  translator/dictionary: allinoneime_personal\n  translator/user_dict: rime_ice\n"
        try early.write(to: patch, atomically: true, encoding: .utf8)
        #expect(try store.applyFuzzyPinyin([]) == .written)
        #expect(try String(contentsOf: patch, encoding: .utf8).hasPrefix(FuzzyPinyin.marker + "\n"))
    }
}

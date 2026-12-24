import Foundation
import Testing
@testable import AllInOneIMECore
import AllInOneIMETestSupport

struct ShapeCodeTests {
    @Test func theSettingNamesATableTheAppCarriesOrIsOff() {
        #expect(ShapeCode.allCases.map(\.rawValue) == ["moqi", "flypy", "wubi86", "cangjie"])
        #expect(ShapeCode.allCases.map(\.table) == ["moqi_aux_code", "flypy_full", "wubi86-code", "cangjie5_quick_code"])
        for off in [nil, "", "off", "ziranma", "zhengma"] { #expect(ShapeCode(setting: off) == nil, "\(off ?? "nil")") }
        #expect(ShapeCode(setting: "wubi86") == .wubi86)
    }

    static let schema = """
        schema:
          schema_id: rime_ice
        engine:
          filters:
            - lua_filter@*corrector  # a comment
            # - lua_filter@*commented_out
            - simplifier@traditionalize
            - lua_filter@*search@radical_pinyin
            - uniquifier
        key_binder:
          search: "`"
        """

    @Test func theSchemasFiltersInOrder() {
        #expect(ShapeCode.filters(ofSchema: Self.schema)
            == ["lua_filter@*corrector", "simplifier@traditionalize", "lua_filter@*search@radical_pinyin", "uniquifier"])
        #expect(ShapeCode.filters(ofSchema: "schema:\n  schema_id: bopomofo\n").isEmpty)
    }

    private func shared(tables: [ShapeCode], script: Bool = true) throws -> URL {
        let shared = TestScratch.temporary("shape-code-\(UUID().uuidString)").appendingPathComponent("shared")
        let fm = FileManager.default
        try fm.createDirectory(at: shared.appendingPathComponent("lua"), withIntermediateDirectories: true)
        try fm.createDirectory(at: shared.appendingPathComponent(ShapeCode.folder), withIntermediateDirectories: true)
        if script { try Data("-- filter".utf8).write(to: shared.appendingPathComponent("lua/\(ShapeCode.luaFilter).lua")) }
        for table in tables {
            try Data("鱼=da\n".utf8).write(to: shared.appendingPathComponent("\(ShapeCode.folder)/\(table.table).txt"))
        }
        try Data(Self.schema.utf8).write(to: shared.appendingPathComponent("rime_ice.schema.yaml"))
        let mspy = Self.schema.replacingOccurrences(of: "schema_id: rime_ice", with: "schema_id: double_pinyin_mspy")
        try Data(mspy.utf8).write(to: shared.appendingPathComponent("double_pinyin_mspy.schema.yaml"))
        try Data("schema:\n  schema_id: bopomofo\n".utf8).write(to: shared.appendingPathComponent("bopomofo.schema.yaml"))
        return shared
    }

    @Test func thePatchTakesRimeIcesPlaceWithTheScriptAndTheTable() throws {
        let shared = try shared(tables: [.moqi])
        defer { try? FileManager.default.removeItem(at: shared.deletingLastPathComponent()) }
        let patch = try #require(ShapeCode.moqi.patch(schema: Self.schema, sharedData: shared, characters: .simplified))
        #expect(patch.contains("  engine/filters/@2: lua_filter@*aux_code\n"), "\(patch)")
        #expect(patch.contains("  aux_code/dictionary: moqi_aux_code\n  aux_code/learn_trigger: \"`\"\n"), "\(patch)")
        #expect(!patch.contains("no_learn_trigger") && !patch.contains("update"), "\(patch)")
        let other = Self.schema.replacingOccurrences(of: "    - lua_filter@*search@radical_pinyin\n", with: "")
        #expect(ShapeCode.moqi.patch(schema: other, sharedData: shared, characters: .simplified)?
            .contains("  engine/filters/@next: lua_filter@*aux_code\n") == true)
        #expect(ShapeCode.cangjie.patch(schema: Self.schema, sharedData: shared, characters: .simplified) == nil)
        let noScript = try self.shared(tables: [.moqi], script: false)
        defer { try? FileManager.default.removeItem(at: noScript.deletingLastPathComponent()) }
        #expect(ShapeCode.moqi.patch(schema: Self.schema, sharedData: noScript, characters: .simplified) == nil)
    }

    @Test func eachPinyinSchemasPatchHasThemAndZhuyinsNever() throws {
        let shared = try shared(tables: ShapeCode.allCases)
        defer { try? FileManager.default.removeItem(at: shared.deletingLastPathComponent()) }
        let user = shared.deletingLastPathComponent().appendingPathComponent("user")
        let schema = shared.appendingPathComponent("rime_ice.schema.yaml")
        func patch(_ id: String) -> String? { try? String(contentsOf: user.appendingPathComponent("\(id).custom.yaml"), encoding: .utf8) }
        func apply(_ code: ShapeCode?, _ scheme: PinyinScheme) throws -> FuzzyPinyin.Outcome {
            try FuzzyPinyin.apply([], characters: .simplified, scheme: scheme, shapeCode: code, schema: schema, userDir: user)
        }
        #expect(try apply(.wubi86, .microsoft) == .written)
        for id in ["rime_ice", "double_pinyin_mspy"] {
            let text = try #require(patch(id), "\(id)")
            #expect(text.hasPrefix(FuzzyPinyin.marker + "\n"))
            #expect(text.contains("  engine/filters/@2: lua_filter@*aux_code\n  aux_code/dictionary: wubi86-code\n"), "\(id): \(text)")
        }
        #expect(try apply(.wubi86, .microsoft) == .unchanged)
        #expect(try apply(.cangjie, .microsoft) == .written)
        #expect(patch("double_pinyin_mspy")?.contains("aux_code/dictionary: cangjie5_quick_code") == true)
        #expect(try apply(.cangjie, .zhuyin) == .written)
        #expect(patch("bopomofo").map { !$0.contains("aux_code") } ?? true, "\(patch("bopomofo") ?? "")")
        #expect(patch("rime_ice")?.contains("lua_filter@*aux_code") == true)
        #expect(try apply(nil, .full) != .unchanged)
        #expect(patch("rime_ice").map { !$0.contains("aux_code") } ?? true)
        #expect(try apply(nil, .full) == .unchanged)
    }
}

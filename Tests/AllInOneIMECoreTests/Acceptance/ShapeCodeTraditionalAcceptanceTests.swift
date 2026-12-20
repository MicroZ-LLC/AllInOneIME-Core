import Foundation
import Testing
@testable import AllInOneIMECore
import AllInOneIMETestSupport

struct ShapeCodeTraditionalAcceptanceTests {
    static let corrector = "lua_filter@*corrector"
    static let conversion = "simplifier@traditionalize"
    static let radical = "lua_filter@*search@radical_pinyin"
    static let between = "simplifier@emoji"
    static let uniquifier = "uniquifier"
    static let filter = "lua_filter@*aux_code"

    static let rimeIce = [corrector, conversion, radical, uniquifier]

    static func schema(_ filters: [String]) -> String {
        "schema:\n  schema_id: rime_ice\nengine:\n  filters:\n"
            + filters.map { "    - \($0)\n" }.joined()
            + "key_binder:\n  search: \"`\"\n"
    }

    private func shared() throws -> URL {
        let shared = TestScratch.temporary("shape-code-traditional-\(UUID().uuidString)").appendingPathComponent("shared")
        let fm = FileManager.default
        try fm.createDirectory(at: shared.appendingPathComponent("lua"), withIntermediateDirectories: true)
        try fm.createDirectory(at: shared.appendingPathComponent(ShapeCode.folder), withIntermediateDirectories: true)
        try Data("-- filter".utf8).write(to: shared.appendingPathComponent("lua/\(ShapeCode.luaFilter).lua"))
        for code in ShapeCode.allCases {
            try Data("鱼=da\n".utf8).write(to: shared.appendingPathComponent("\(ShapeCode.folder)/\(code.table).txt"))
        }
        return shared
    }

    private func filterLines(_ code: ShapeCode, _ filters: [String], _ characters: ChineseCharacters) throws -> [String] {
        let shared = try shared()
        defer { try? FileManager.default.removeItem(at: shared.deletingLastPathComponent()) }
        let patch = try #require(code.patch(schema: Self.schema(filters), sharedData: shared, characters: characters))
        #expect(patch.contains("  aux_code/dictionary: \(code.table)\n  aux_code/learn_trigger: \"`\"\n"), "\(patch)")
        return patch.split(separator: "\n").map(String.init).filter { $0.contains("engine/filters/") }
    }

    static let traditional: [ChineseCharacters] = [.taiwan, .hongkong]
    static let simplifiedIndexed: [ShapeCode] = [.wubi86, .flypy]
    static let traditionalIndexed: [ShapeCode] = [.moqi, .cangjie]

    @Test(arguments: ShapeCode.allCases)
    func simplifiedTakesRimeIcesPlace(code: ShapeCode) throws {
        #expect(try filterLines(code, Self.rimeIce, .simplified) == ["  engine/filters/@2: \(Self.filter)"])
        let later = [Self.corrector, Self.conversion, Self.between, Self.radical, Self.uniquifier]
        #expect(try filterLines(code, later, .simplified) == ["  engine/filters/@3: \(Self.filter)"])
    }

    @Test(arguments: ShapeCode.allCases)
    func simplifiedWithoutRimeIcesFilterComesAfterTheOthers(code: ShapeCode) throws {
        let filters = [Self.corrector, Self.conversion, Self.uniquifier]
        #expect(try filterLines(code, filters, .simplified) == ["  engine/filters/@next: \(Self.filter)"])
    }

    @Test(arguments: Self.simplifiedIndexed, Self.traditional)
    func traditionalFiltersBeforeTheConversion(code: ShapeCode, characters: ChineseCharacters) throws {
        #expect(try filterLines(code, Self.rimeIce, characters) == [
            "  engine/filters/@1: \(Self.filter)",
            "  engine/filters/@2: \(Self.conversion)",
        ])
    }

    @Test(arguments: Self.simplifiedIndexed, Self.traditional)
    func traditionalShiftsTheFiltersBetweenOneSlot(code: ShapeCode, characters: ChineseCharacters) throws {
        let filters = [Self.corrector, Self.conversion, Self.between, Self.radical, Self.uniquifier]
        #expect(try filterLines(code, filters, characters) == [
            "  engine/filters/@1: \(Self.filter)",
            "  engine/filters/@2: \(Self.conversion)",
            "  engine/filters/@3: \(Self.between)",
        ])
    }

    @Test(arguments: Self.simplifiedIndexed, Self.traditional)
    func traditionalWithTheConversionFirst(code: ShapeCode, characters: ChineseCharacters) throws {
        #expect(try filterLines(code, [Self.conversion, Self.radical], characters) == [
            "  engine/filters/@0: \(Self.filter)",
            "  engine/filters/@1: \(Self.conversion)",
        ])
    }

    @Test(arguments: Self.simplifiedIndexed, Self.traditional)
    func traditionalWithoutRimeIcesFilterInsertsBeforeTheConversion(code: ShapeCode, characters: ChineseCharacters) throws {
        let filters = [Self.corrector, Self.conversion, Self.uniquifier]
        #expect(try filterLines(code, filters, characters) == ["  \"engine/filters/@before 1\": \(Self.filter)"])
        let first = [Self.conversion, Self.uniquifier]
        #expect(try filterLines(code, first, characters) == ["  \"engine/filters/@before 0\": \(Self.filter)"])
    }

    @Test(arguments: Self.traditionalIndexed, Self.traditional)
    func moqiAndCangjieNeverReorder(code: ShapeCode, characters: ChineseCharacters) throws {
        #expect(try filterLines(code, Self.rimeIce, characters) == ["  engine/filters/@2: \(Self.filter)"])
        let between = [Self.corrector, Self.conversion, Self.between, Self.radical, Self.uniquifier]
        #expect(try filterLines(code, between, characters) == ["  engine/filters/@3: \(Self.filter)"])
        let noRadical = [Self.corrector, Self.conversion, Self.uniquifier]
        #expect(try filterLines(code, noRadical, characters) == ["  engine/filters/@next: \(Self.filter)"])
        let shared = try shared()
        defer { try? FileManager.default.removeItem(at: shared.deletingLastPathComponent()) }
        let schema = Self.schema(Self.rimeIce)
        #expect(code.patch(schema: schema, sharedData: shared, characters: characters)
            == code.patch(schema: schema, sharedData: shared, characters: .simplified))
    }

    @Test(arguments: Self.simplifiedIndexed, Self.traditional)
    func traditionalWithoutAConversionStaysInPlace(code: ShapeCode, characters: ChineseCharacters) throws {
        #expect(try filterLines(code, [Self.corrector, Self.radical, Self.uniquifier], characters)
            == ["  engine/filters/@1: \(Self.filter)"])
        #expect(try filterLines(code, [Self.corrector, Self.uniquifier], characters)
            == ["  engine/filters/@next: \(Self.filter)"])
    }

    @Test(arguments: Self.simplifiedIndexed, Self.traditional)
    func traditionalWithTheConversionAfterRimeIcesFilterStaysInPlace(code: ShapeCode, characters: ChineseCharacters) throws {
        let filters = [Self.corrector, Self.radical, Self.conversion, Self.uniquifier]
        #expect(try filterLines(code, filters, characters) == ["  engine/filters/@1: \(Self.filter)"])
        let between = [Self.corrector, Self.radical, Self.between, Self.conversion, Self.uniquifier]
        #expect(try filterLines(code, between, characters) == ["  engine/filters/@1: \(Self.filter)"])
    }

    @Test(arguments: ShapeCode.allCases)
    func taiwanAndHongKongPatchTheSame(code: ShapeCode) throws {
        let shared = try shared()
        defer { try? FileManager.default.removeItem(at: shared.deletingLastPathComponent()) }
        let schemas = [
            Self.rimeIce,
            [Self.corrector, Self.conversion, Self.between, Self.radical, Self.uniquifier],
            [Self.corrector, Self.conversion, Self.uniquifier],
            [Self.corrector, Self.radical, Self.uniquifier],
            [Self.corrector, Self.radical, Self.conversion, Self.uniquifier],
        ].map(Self.schema)
        for schema in schemas {
            let taiwan = try #require(code.patch(schema: schema, sharedData: shared, characters: .taiwan))
            #expect(taiwan == code.patch(schema: schema, sharedData: shared, characters: .hongkong), "\(schema)")
        }
    }
}

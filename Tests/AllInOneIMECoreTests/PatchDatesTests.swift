import AllInOneIMETestSupport
import Foundation
import Testing
@testable import AllInOneIMECore

struct PatchDatesTests {
    let user = TestScratch.temporary("patch-dates-\(UUID().uuidString)")
    var build: URL { user.appendingPathComponent("build") }
    let recorded = 1_794_379_400

    func source(_ name: String, _ text: String, at: TimeInterval) throws -> URL {
        let url = user.appendingPathComponent(name)
        try FileManager.default.createDirectory(at: user, withIntermediateDirectories: true)
        try Data(text.utf8).write(to: url)
        try FileManager.default.setAttributes([.modificationDate: Date(timeIntervalSince1970: at)], ofItemAtPath: url.path)
        return url
    }

    func compiled(_ name: String, recording id: String, _ time: Int, at: TimeInterval, lineEnd: String = "\n") throws {
        try FileManager.default.createDirectory(at: build, withIntermediateDirectories: true)
        let text = "__build_info:\n  rime_version: 1.16.1\n  timestamps:\n    default: 1794369321\n    \(id): \(time)\n"
            + "    rime_ice.schema: 1794369320\nschema:\n  schema_id: x\n"
        let url = build.appendingPathComponent(name)
        try Data(text.replacingOccurrences(of: "\n", with: lineEnd).utf8).write(to: url)
        try FileManager.default.setAttributes([.modificationDate: Date(timeIntervalSince1970: at)], ofItemAtPath: url.path)
    }

    func date(_ url: URL) throws -> TimeInterval {
        try #require(FileManager.default.attributesOfItem(atPath: url.path)[.modificationDate] as? Date).timeIntervalSince1970
    }

    @Test(arguments: ["\n", "\r\n"])
    func aPatchWrittenInTheSecondLibrimeRecordedIsDatedTheNext(lineEnd: String) throws {
        defer { try? FileManager.default.removeItem(at: user) }
        let base = TimeInterval(recorded)
        let patch = try source("rime_ice.custom.yaml", FuzzyPinyin.marker + "\npatch:\n", at: base + 0.7)
        try compiled("rime_ice.schema.yaml", recording: "rime_ice.custom", recorded, at: base + 0.4, lineEnd: lineEnd)
        try PersonalDictionaryStore.datePatches(userDirectory: user, since: nil)
        #expect(try date(patch) == base + 1.5)
        #expect(FileManager.default.fileExists(atPath: build.appendingPathComponent("rime_ice.schema.yaml").path))
        try PersonalDictionaryStore.datePatches(userDirectory: user, since: nil)
        #expect(try date(patch) == base + 1.5)
    }

    @Test func oneLibrimeCompiledOrSeesChangedIsLeftAlone() throws {
        defer { try? FileManager.default.removeItem(at: user) }
        let base = TimeInterval(recorded)
        let compiledAlready = try source("rime_ice.custom.yaml", FuzzyPinyin.marker + "\npatch:\n", at: base + 0.2)
        try compiled("rime_ice.schema.yaml", recording: "rime_ice.custom", recorded, at: base + 0.4)
        let otherSecond = try source("double_pinyin_flypy.custom.yaml", FuzzyPinyin.marker + "\npatch:\n", at: base + 1.5)
        try compiled("double_pinyin_flypy.schema.yaml", recording: "double_pinyin_flypy.custom", recorded, at: base + 0.4)
        let users = try source("bopomofo.custom.yaml", "patch:\n  menu/page_size: 9\n", at: base + 0.7)
        try compiled("bopomofo.schema.yaml", recording: "bopomofo.custom", recorded, at: base + 0.4)
        let notCompiled = try source("double_pinyin.custom.yaml", FuzzyPinyin.marker + "\npatch:\n", at: base + 0.7)
        try PersonalDictionaryStore.datePatches(userDirectory: user, since: nil)
        #expect(try date(compiledAlready) == base + 0.2)
        #expect(try date(otherSecond) == base + 1.5)
        #expect(try date(users) == base + 0.7)
        #expect(try date(notCompiled) == base + 0.7)
    }

    @Test func oneWrittenWhileTheLastDeploymentRanOrAllAreDated() throws {
        defer { try? FileManager.default.removeItem(at: user) }
        let base = TimeInterval(recorded)
        let patch = try source("rime_ice.custom.yaml", FuzzyPinyin.marker + "\npatch:\n", at: base + 0.3)
        try compiled("rime_ice.schema.yaml", recording: "rime_ice.custom", recorded, at: base + 0.4)
        try PersonalDictionaryStore.datePatches(userDirectory: user, since: Date(timeIntervalSince1970: base + 0.5))
        #expect(try date(patch) == base + 0.3)
        try PersonalDictionaryStore.datePatches(userDirectory: user, since: Date(timeIntervalSince1970: base + 0.1))
        #expect(try date(patch) == base + 1.5)

        let list = try source("default.custom.yaml", PinyinScheme.schemaListPatch(["rime_ice", "bopomofo"]), at: base + 0.2)
        try compiled("default.yaml", recording: "default.custom", recorded, at: base + 0.4)
        try PersonalDictionaryStore.datePatches(userDirectory: user, since: nil)
        #expect(try date(list) == base + 0.2)
        try PersonalDictionaryStore.datePatches(userDirectory: user, since: nil, all: true)
        #expect(try date(list) == base + 1.5)
    }

    @Test func writingThePatchLeavesWhatLibrimeCompiled() throws {
        defer { try? FileManager.default.removeItem(at: user) }
        let schema = user.appendingPathComponent("shared/rime_ice.schema.yaml")
        try FileManager.default.createDirectory(at: schema.deletingLastPathComponent(), withIntermediateDirectories: true)
        try Data("schema:\n  schema_id: rime_ice\nspeller:\n  algebra:\n    - abbrev/^([a-z]).+$/$1/\n".utf8).write(to: schema)
        for name in ["rime_ice.schema.yaml", "double_pinyin_flypy.schema.yaml"] {
            try compiled(name, recording: "rime_ice.custom", recorded, at: TimeInterval(recorded))
        }
        #expect(try FuzzyPinyin.apply(["n-l"], scheme: .xiaohe, schema: schema, userDir: user) == .written)
        #expect(try FuzzyPinyin.apply([], scheme: .full, schema: schema, userDir: user) == .removed)
        for name in ["rime_ice.schema.yaml", "double_pinyin_flypy.schema.yaml"] {
            #expect(FileManager.default.fileExists(atPath: build.appendingPathComponent(name).path), "\(name)")
        }
    }

    @Test(arguments: ["\n", "\r\n"])
    func theTimeLibrimeRecordedIsRead(lineEnd: String) throws {
        defer { try? FileManager.default.removeItem(at: user) }
        try compiled("rime_ice.schema.yaml", recording: "rime_ice.custom", 42, at: 0, lineEnd: lineEnd)
        let url = build.appendingPathComponent("rime_ice.schema.yaml")
        #expect(PersonalDictionaryStore.recordedTime(of: "rime_ice.custom", in: url) == 42)
        #expect(PersonalDictionaryStore.recordedTime(of: "rime_ice.schema", in: url) == 1_794_369_320)
        #expect(PersonalDictionaryStore.recordedTime(of: "bopomofo.custom", in: url) == nil)
        try Data("schema:\n  schema_id: x\n".utf8).write(to: url)
        #expect(PersonalDictionaryStore.recordedTime(of: "rime_ice.custom", in: url) == nil)
    }
}

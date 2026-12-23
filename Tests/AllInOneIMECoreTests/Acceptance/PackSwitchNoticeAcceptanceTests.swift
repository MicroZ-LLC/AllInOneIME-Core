import Foundation
import Testing
@testable import AllInOneIMECore

@Suite("A pack is switched when the app says so: what the user is told when no newer pack goes in", .serialized)
struct PackSwitchNoticeAcceptanceTests {
    typealias Rig = PackSwitchRig

    enum Picked: String, CaseIterable, Sendable, CustomTestStringConvertible {
        case nothing, quick, cangjieCodes

        var testDescription: String { rawValue }
        var config: Config {
            var config = Config.fresh
            config.setOrder([Language.chinese, .english])
            if self == .quick { config.pinyinScheme = PinyinScheme.quick.rawValue }
            if self == .cangjieCodes { config.shapeCode = ShapeCode.cangjie.rawValue }
            return config
        }
        var whatAnOldPackLacks: String? {
            switch self {
            case .nothing: return nil
            case .quick: return "Quick (Sucheng) needs a newer Chinese language pack; until then pinyin types as before"
            case .cangjieCodes: return "Cangjie shape codes need a newer Chinese language pack; until then pinyin types as before"
            }
        }
    }

    enum Failing: String, CaseIterable, Sendable, CustomTestStringConvertible {
        case aVersionThatDidNotType, threeFailuresInARow

        var testDescription: String { rawValue }
        func happens(to rig: Rig) async throws {
            switch self {
            case .aVersionThatDidNotType: try await rig.refuse("1.2.0")
            case .threeFailuresInARow: try rig.keep(target: "1.2.0", failures: 3)
            }
        }
    }

    static let didNotGoIn = "A newer Chinese language pack couldn't be installed automatically; the installed one stays in use"
    static let didNotGoInInChinese = "新版的中文语言包没能自动装上，装着的这个照常用"

    private func state(_ rig: Rig, _ picked: Picked) -> Doctor.Facts.Pack { .of(rig.pack, in: rig.store, for: picked.config) }

    private func rows(_ rig: Rig, _ picked: Picked, language: String = "en") -> [Doctor.Finding] {
        var facts = Doctor.Facts()
        facts.config = picked.config
        facts.packs = [.chinese: state(rig, picked)]
        return Doctor.findings(facts, language: language).filter { $0.area == .languagePacks }
    }

    private func isTold(_ sentence: String, _ rig: Rig, _ picked: Picked) {
        let rows = rows(rig, picked)
        let notice = rows.first { $0.status == .warning }
        #expect(notice?.detail == sentence)
        #expect(notice?.title == "The Chinese language pack needs an update" && notice?.fix == .downloadPack(.chinese))
        #expect(rows.count == 2 && rows.contains { $0.status == .ok && $0.title.contains("Chinese") }, "it is still installed: \(rows)")
    }

    @Test(arguments: Picked.allCases, Failing.allCases)
    func aPackThatHasWhatIsPickedIsNotCalledTooOldForIt(picked: Picked, failing: Failing) async throws {
        let rig = try Rig(installed: "1.1.0")
        defer { rig.cleanUp() }
        #expect(state(rig, picked) == .installed, "the control")
        try await failing.happens(to: rig)
        #expect(state(rig, picked) == .outdated && rig.version == "1.1.0")
        isTold(Self.didNotGoIn, rig, picked)
        #expect(rows(rig, picked, language: "zh-Hans").contains { $0.detail == Self.didNotGoInInChinese })
    }

    @Test(arguments: Picked.allCases, Failing.allCases)
    func aPackTooOldForWhatIsPickedIsCalledThatAlsoWhenItsUpdatesFail(picked: Picked, failing: Failing) async throws {
        let rig = try Rig(installed: "1.0.0", without: #require(LanguagePack.chinesePinyin.ownFiles).files)
        defer { rig.cleanUp() }
        #expect(state(rig, picked) == (picked == .nothing ? .installed : .lacksFiles), "the control")
        try await failing.happens(to: rig)
        #expect(state(rig, picked) == (picked == .nothing ? .outdated : .lacksFiles) && rig.version == "1.0.0")
        isTold(picked.whatAnOldPackLacks ?? Self.didNotGoIn, rig, picked)
    }
}

import Foundation
import Testing
@testable import AllInOneIMECore

@Suite struct SentenceModelHeldBackAcceptanceTests {
    private typealias World = SentenceModelWorld

    static let schemes = PinyinScheme.allCases.filter(\.isPinyin)
    private static let mine = "patch:\n  menu/page_size: 9\n"

    private func heldBack(_ world: World, _ scheme: PinyinScheme) -> String? {
        SentenceModel.heldBackFile(userDirectory: world.user, scheme: scheme)
    }

    @Test(arguments: schemes)
    func theUsersOwnFileOfTheSchemeHoldsItBackAndIsNamed(scheme: PinyinScheme) throws {
        let world = try World()
        try world.addModel()
        let own = world.own(scheme.schema)
        try Self.mine.write(to: own, atomically: true, encoding: .utf8)
        _ = try world.apply(scheme: scheme)
        #expect(try world.text(own) == Self.mine)
        let name = "\(scheme.schema).custom.yaml"
        #expect(heldBack(world, scheme) == name)
        let note = UIText.sentenceModelHeldBack(name)
        #expect(note.contains(name), "\(note)")
        if scheme != .full { #expect(!note.contains("rime_ice.custom.yaml"), "\(note)") }
    }

    @Test(arguments: schemes)
    func nothingHoldsItBackWithNoFileOrTheAppsOwn(scheme: PinyinScheme) throws {
        let world = try World()
        #expect(heldBack(world, scheme) == nil)
        try world.addModel()
        _ = try world.apply(scheme: scheme)
        World.expectGrammar(try world.text(world.own(scheme.schema)))
        #expect(heldBack(world, scheme) == nil)
    }

    @Test(arguments: schemes)
    func anotherShuangpinsFileDoesNotHoldItBack(scheme: PinyinScheme) throws {
        let world = try World()
        for other in PinyinScheme.shuangpin where other != scheme {
            try Self.mine.write(to: world.own(other.schema), atomically: true, encoding: .utf8)
        }
        #expect(heldBack(world, scheme) == nil)
    }

    @Test(arguments: PinyinScheme.shuangpin)
    func theUsersOwnFullPinyinFileStopsShuangpinTooAndIsNamed(scheme: PinyinScheme) throws {
        let world = try World()
        try world.addModel()
        try Self.mine.write(to: world.patch, atomically: true, encoding: .utf8)
        #expect(try world.apply(scheme: scheme) == .unchanged)
        #expect(!FileManager.default.fileExists(atPath: world.own(scheme.schema).path))
        #expect(heldBack(world, scheme) == "rime_ice.custom.yaml")
    }
}

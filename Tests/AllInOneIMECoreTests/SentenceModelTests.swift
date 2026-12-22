import Foundation
import Testing
@testable import AllInOneIMECore

@Suite struct SentenceModelTests {
    @Test func theRowIsHiddenWhileTheModelIsNotShipped() {
        #expect(!SentenceModel.showsRow(typing: .full, installed: false))
        #expect(SentenceModel.showsRow(typing: .full, installed: true))
        #expect(SentenceModel.showsRow(typing: .wubi, installed: true))
    }

    @Test func onceShippedTheRowShowsForPinyinOnly() {
        Features.$sentenceModelInTests.withValue(true) {
            #expect(SentenceModel.showsRow(typing: .full, installed: false))
            #expect(SentenceModel.showsRow(typing: .xiaohe, installed: false))
            for scheme in [PinyinScheme.zhuyin, .wubi, .quick] {
                #expect(!SentenceModel.showsRow(typing: scheme, installed: false), "\(scheme)")
                #expect(SentenceModel.showsRow(typing: scheme, installed: true), "\(scheme)")
            }
        }
    }

    @Test func onlyAPatchTheUserWroteHoldsTheModelBack() throws {
        let user = FileManager.default.temporaryDirectory.appendingPathComponent("sentence-model-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: user, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: user) }
        let patch = user.appendingPathComponent(FuzzyPinyin.fileName)
        #expect(SentenceModel.heldBackFile(userDirectory: user, scheme: .full) == nil)
        try (FuzzyPinyin.marker + "\npatch:\n").write(to: patch, atomically: true, encoding: .utf8)
        #expect(SentenceModel.heldBackFile(userDirectory: user, scheme: .full) == nil)
        try "patch:\n  menu/page_size: 9\n".write(to: patch, atomically: true, encoding: .utf8)
        #expect(SentenceModel.heldBackFile(userDirectory: user, scheme: .full) == FuzzyPinyin.fileName)
    }
}

@Suite struct SentenceModelInstallTests {
    @Test func aLibraryOfOnesOwnOffersTheModelBeforeItShips() {
        #expect(LanguagePack.installable(arguments: ["zh-sentences"]) == LanguagePack.catalog)
        #expect(LanguagePack.installable(arguments: ["zh-sentences", "--library", "x"]).last == .chineseSentences)
    }
}

import Testing
@testable import AllInOneIMECore

@Suite("Spaces between Chinese and English: addresses and short paths")
struct MixedSpacingSlashAcceptanceTests {
    static let slashed = ["example.com/文档", "docs/目录", "feature/登录", "看看example.com/文档", "分支是 feature/登录",
                          "开/关", "是and/or"]

    @Test(arguments: slashed)
    func noSpaceBeforeAWordInARunWithASlash(_ before: String) {
        #expect(!MixedSpacing.isEdge(before: before, afterEnglishPick: false, picked: "API"), "\(before)")
    }

    @Test(arguments: ["example.com/API", "docs/README", "feature/login", "and/or"])
    func noSpaceAfterAWordPickedInARunWithASlash(_ before: String) {
        #expect(!MixedSpacing.isEdge(before: before, afterEnglishPick: true, picked: "的"), "\(before)")
    }

    @Test(arguments: ["我们用", "docs/目录 里用", "看 and/or 这里用", "example.com/文档\n我们用", "版本2.0用", "看看example.com的"])
    func aRunWithoutASlashStillGetsItsSpace(_ before: String) {
        #expect(MixedSpacing.isEdge(before: before, afterEnglishPick: false, picked: "API"), "\(before)")
    }

    @Test(arguments: ["我们用 Bedrock", "docs/目录 里用 Bedrock"])
    func chineseAfterAWordStillGetsItsSpace(_ before: String) {
        #expect(MixedSpacing.isEdge(before: before, afterEnglishPick: true, picked: "的"), "\(before)")
    }
}

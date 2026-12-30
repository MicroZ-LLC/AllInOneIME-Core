import Foundation

extension UIText {
    public static var sentenceModelTitle: String { tr("长句更准", "Better long sentences") }

    public static var sentenceModelNote: String {
        tr(
            "可选下载，约 366 MB。整句拼音更常一次打对；只在这台 Mac 上用，不联网。",
            "Optional download, about 366 MB. Long pinyin comes out right more often; it runs on this Mac only.")
    }

    public static var sentenceModelSource: String {
        tr(
            "作者 amzxyz（万象拼音），从作者的 GitHub 下载，CC BY 4.0",
            "By amzxyz (Wanxiang Pinyin), downloaded from the author's GitHub, CC BY 4.0")
    }

    public static func sentenceModelHeldBack(_ file: String) -> String {
        tr("你自己的 \(file) 没有改动，模型没有启用", "Your own \(file) was left as is, so this isn't in use")
    }
}

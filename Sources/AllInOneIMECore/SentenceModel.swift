import Foundation

public enum SentenceModel {
    public static let language = "wanxiang-lts-zh-hans"
    public static let fileName = language + ".gram"
    public static let patchLines = [
        ("grammar/language", language),
        ("grammar/collocation_max_length", "6"),
        ("grammar/collocation_min_length", "3"),
        ("grammar/collocation_penalty", "-18"),
        ("grammar/non_collocation_penalty", "-6"),
        ("grammar/weak_collocation_penalty", "-100"),
        ("grammar/rear_penalty", "-21"),
        ("translator/contextual_suggestions", "false"),
        ("translator/max_homophones", "12"),
    ].map { "  \($0.0): \($0.1)\n" }.joined()

    public static func isPresent(in sharedData: URL) -> Bool {
        RecordedSize.matches(sharedData.appendingPathComponent(fileName))
    }

    public static let readAhead = FileReadAhead()

    public static func followForReadAhead(sharedData: URL?) {
        let present = sharedData.flatMap { isPresent(in: $0) ? $0 : nil }
        readAhead.follow(present?.appendingPathComponent(fileName))
    }

    public static func added(to patch: String?, sharedData: URL) -> String? {
        guard isPresent(in: sharedData) else { return patch }
        return (patch ?? FuzzyPinyin.marker + "\npatch:\n") + patchLines
    }

    public static func showsRow(typing scheme: PinyinScheme, installed: Bool, offered: Bool = false) -> Bool {
        installed || (Features.sentenceModel || offered) && scheme.isPinyin
    }

    public static func heldBackFile(userDirectory: URL, scheme: PinyinScheme) -> String? {
        let schemeFile = scheme.isShuangpin ? ["\(scheme.schema).custom.yaml"] : []
        return ([FuzzyPinyin.fileName] + schemeFile).first { isUsersOwn(userDirectory.appendingPathComponent($0)) }
    }

    private static func isUsersOwn(_ patch: URL) -> Bool {
        guard FileManager.default.fileExists(atPath: patch.path) else { return false }
        return (try? Data(contentsOf: patch))?.starts(with: Data("# Written by AllInOneIME:".utf8)) != true
    }
}

extension LanguagePack {
    public static let chineseSentences = LanguagePack(
        id: "zh-sentences", language: .chinese, requiredFiles: ["pack.json", SentenceModel.fileName],
        name: LocalizedText(en: "Sentence model", zh: "长句模型"))

    public static var downloadable: [LanguagePack] { Features.sentenceModel ? catalog + [chineseSentences] : catalog }

    public static func installable(arguments: [String]) -> [LanguagePack] {
        arguments.contains("--library") ? catalog + [chineseSentences] : downloadable
    }

    var sizeCheckedFile: String? { self == .chineseSentences ? SentenceModel.fileName : nil }

    public var addOns: [LanguagePack] { self == .chinesePinyin ? [.chineseSentences] : [] }
}

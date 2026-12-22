import Foundation

public enum SentenceModel {
    public static let language = ""
    public static let fileName = ""
    public static let patchLines = ""

    public static func isPresent(in sharedData: URL) -> Bool { false }

    public static func added(to patch: String?, sharedData: URL) -> String? { patch }
}

extension LanguagePack {
    public static let chineseSentences = LanguagePack(id: "", language: .chinese, requiredFiles: [],
                                                      name: LocalizedText(en: "", zh: ""))
    public static let downloadable: [LanguagePack] = []
    public var addOns: [LanguagePack] { [] }
}

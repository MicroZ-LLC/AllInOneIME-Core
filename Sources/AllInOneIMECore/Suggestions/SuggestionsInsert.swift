import Foundation

public enum SuggestionsInsert: String, CaseIterable, Codable, Sendable {
    case source
    case id
    case title
    case titleAndLink
    case markdownLink

    public var templates: [String]? {
        switch self {
        case .source: return nil
        case .id: return ["{arg}"]
        case .title: return ["{arg} {title}", "{arg}"]
        case .titleAndLink: return ["{arg} {title} {url}", "{arg} {title}", "{arg}"]
        case .markdownLink: return ["[{title}]({url})", "{arg}"]
        }
    }

    public var label: String {
        switch self {
        case .source: return tr("来源的默认", "Source's default")
        case .id: return tr("只有 ID", "ID only")
        case .title: return tr("带标题", "With title")
        case .titleAndLink: return tr("带标题和链接", "With title and link")
        case .markdownLink: return tr("Markdown 链接", "Markdown link")
        }
    }

    public static var offered: [SuggestionsInsert] { [.title, .titleAndLink, .markdownLink] }

    public static var help: String {
        tr(
            "建议的行插入什么，比如带标题是「#1234 Fix login」，Markdown 链接是「[Fix login](https://…)」；默认按插件或命令自己定的。",
            "What a suggestion row puts in, such as \"#1234 Fix login\" with title or \"[Fix login](https://…)\" as a Markdown link; by default what its plugin or command says."
        )
    }

    public static var chosenIn: String {
        tr("建议的行插入什么：设置 →「命令」→「脚本、来源和建议」", "What a row inserts: Settings → Commands → Scripts, Sources and Suggestions")
    }
}

public enum AppInsertChoice: Hashable, Sendable, RawRepresentable {
    case insert(SuggestionsInsert)
    case off

    public init?(rawValue: String) {
        if rawValue == "off" {
            self = .off
        } else if let insert = SuggestionsInsert(rawValue: rawValue) {
            self = .insert(insert)
        } else {
            return nil
        }
    }

    public var rawValue: String {
        switch self {
        case let .insert(insert): return insert.rawValue
        case .off: return "off"
        }
    }

    public static var offered: [AppInsertChoice] { SuggestionsInsert.offered.map(AppInsertChoice.insert) + [.off] }

    public var label: String {
        switch self {
        case let .insert(insert): return insert.label
        case .off: return tr("关闭", "Off", key: "suggestionsInsert.off")
        }
    }
}

extension AppProfile {
    public var insertChoice: AppInsertChoice? {
        get { suggestions == false ? .off : suggestionsInsert.map(AppInsertChoice.insert) }
        set {
            switch newValue {
            case .off?: suggestions = false
            case let .insert(insert)?: (suggestions, suggestionsInsert) = (nil, insert)
            case nil: (suggestions, suggestionsInsert) = (nil, nil)
            }
        }
    }
}

extension SuggestionsSettings {
    public func insert(for app: String?) -> SuggestionsInsert {
        if let app, let own = appInserts.first(where: { $0.key.caseInsensitiveCompare(app) == .orderedSame })?.value { return own }
        return insert ?? .source
    }
}

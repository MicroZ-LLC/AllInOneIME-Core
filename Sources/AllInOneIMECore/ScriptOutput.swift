import Foundation

public enum ScriptOutput: Hashable, Sendable {
    case text(String)
    case summary(String, detail: String?)
    case list(ScriptList)

    public static func parse(_ text: String) -> ScriptOutput {
        guard text.drop(while: \.isWhitespace).hasPrefix("{"), let data = text.data(using: .utf8),
            let object = (try? OutsideJSON.object(with: data)) as? [String: Any]
        else { return .text(text) }
        if let items = object["items"] as? [[String: Any]] {
            return .list(
                ScriptList(
                    items: items.compactMap(ScriptItem.init(json:)).prefix(ScriptList.maxItems).map { $0 },
                    rerun: (object["rerun"] as? NSNumber)?.doubleValue))
        }
        if let summary = object["summary"].map({ "\($0)" }) {
            return .summary(summary, detail: object["detail"].map { "\($0)" })
        }
        return .text(text)
    }

    public var lines: [String] {
        switch self {
        case let .text(text):
            return text.split(whereSeparator: \.isNewline).map { $0.trimmingCharacters(in: .whitespaces) }.filter { !$0.isEmpty }
        case let .summary(summary, detail): return [summary] + (detail.map { [$0] } ?? [])
        case let .list(list): return list.items.map(\.title)
        }
    }

    public var isEmpty: Bool {
        switch self {
        case let .text(text): return text.isEmpty
        case let .summary(summary, _): return summary.isEmpty
        case let .list(list): return list.items.isEmpty
        }
    }

    public var headline: String? {
        if case let .summary(summary, _) = self { return summary.isEmpty ? nil : summary }
        if case .list = self { return nil }
        return lines.last
    }

    public var notificationBody: String? {
        if case let .summary(summary, detail) = self, let detail, !detail.isEmpty { return summary + "\n" + detail }
        return headline
    }

    public var copyText: String {
        switch self {
        case let .text(text): return text
        case let .summary(summary, detail): return [summary, detail].compactMap { $0 }.joined(separator: "\n")
        case let .list(list): return list.items.map(\.title).joined(separator: "\n")
        }
    }
}

public struct ScriptList: Hashable, Sendable {
    public var items: [ScriptItem]
    public var rerun: Double?

    public init(items: [ScriptItem], rerun: Double? = nil) {
        self.items = items
        self.rerun = rerun.map { max($0, Self.minimumRerun) }
    }

    public static let maxItems = 50
    public static let minimumRerun: Double = 0.5
}

public struct ScriptItem: Hashable, Sendable {
    public enum Action: String, Hashable, Sendable {
        case insert
        case open
        case copy
        case run
    }

    public var title: String
    public var subtitle: String?
    public var arg: String?
    public var action: Action
    public var valid: Bool
    public var copy: String?
    public var autocomplete: String?

    public init(
        title: String, subtitle: String? = nil, arg: String? = nil, action: Action? = nil, valid: Bool = true,
        copy: String? = nil, autocomplete: String? = nil
    ) {
        self.title = title
        self.subtitle = subtitle
        self.arg = arg
        self.action = action ?? Self.defaultAction(for: arg)
        self.valid = valid
        self.copy = copy
        self.autocomplete = autocomplete
    }

    init?(json: [String: Any]) {
        guard let title = json["title"].map({ "\($0)" }), !title.isEmpty else { return nil }
        let arg = (json["arg"] as? [Any])?.first.map { "\($0)" } ?? json["arg"].map { "\($0)" }
        let text = json["text"] as? [String: Any]
        self.init(
            title: title, subtitle: json["subtitle"].map { "\($0)" }, arg: arg,
            action: (json["action"] as? String).flatMap(Action.init(rawValue:)),
            valid: (json["valid"] as? Bool) ?? true, copy: text?["copy"].map { "\($0)" },
            autocomplete: json["autocomplete"].map { "\($0)" })
    }

    static func defaultAction(for arg: String?) -> Action {
        guard let arg else { return .insert }
        let lower = arg.lowercased()
        let opens =
            lower.hasPrefix("http://") || lower.hasPrefix("https://") || lower.hasPrefix("file://")
            || (CorePaths.isAbsolute(arg) && !namesShare(arg)) || arg.hasPrefix("~/")
        return opens ? .open : .insert
    }

    static func namesShare(_ path: String) -> Bool {
        #if os(Windows)
        let start = Array(path.prefix(2))
        return start.count == 2 && start.allSatisfy(CorePaths.isSeparator)
        #else
        return false
        #endif
    }

    public var insertText: String { arg ?? title }

    public var copyText: String { copy ?? arg ?? title }

    public var openURL: URL? {
        guard let target = openTarget else { return nil }
        let lower = target.lowercased()
        if lower.hasPrefix("http://") || lower.hasPrefix("https://") {
            guard let url = URL(string: target), url.host != nil else { return nil }
            return url
        }
        var folder: ObjCBool = false
        guard CorePaths.isAbsolute(target), !Self.namesShare(target), FileManager.default.fileExists(atPath: target, isDirectory: &folder)
        else { return nil }
        if Self.runnableExtensions.contains((target as NSString).pathExtension.lowercased()) { return nil }
        #if os(Windows)
        if !folder.boolValue, FileManager.default.isExecutableFile(atPath: target) { return nil }
        #else
        if !folder.boolValue, access(target, X_OK) == 0 { return nil }
        #endif
        return URL(fileURLWithPath: target)
    }

    public static let runnableExtensions: Set<String> = {
        var kinds: Set<String> = [
            "sh", "bash", "zsh", "csh", "tcsh", "ksh", "fish", "command", "tool", "terminal",
            "py", "pyw", "rb", "pl", "php", "lua", "tcl", "js", "jar", "applescript", "scpt", "workflow", "action",
        ]
        #if os(Windows)
        kinds.formUnion([
            "exe", "com", "bat", "cmd", "scr", "cpl", "msc", "pif", "lnk", "url", "appref-ms", "ps1", "psm1",
            "vbs", "vbe", "jse", "wsf", "wsh", "hta", "msi", "msp", "reg", "inf",
        ])
        #endif
        return kinds
    }()

    public var openTarget: String? {
        guard let arg else { return nil }
        if arg.hasPrefix("~/") { return (arg as NSString).expandingTildeInPath }
        if arg.lowercased().hasPrefix("file://") { return URL(string: arg)?.path ?? arg }
        return arg
    }
}

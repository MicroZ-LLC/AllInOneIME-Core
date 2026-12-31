import Foundation
#if canImport(FoundationNetworking)
import FoundationNetworking
#endif

public protocol NoteDestination: Sendable {
    var name: String { get }
    var leavesDevice: Bool { get }
    func save(_ draft: NoteDraft) async throws -> SavedNoteRef
    func check() async throws -> String
}

public struct NoteDraft: Equatable, Sendable {
    public var text: String
    public var created: Date
    public var timeZone: TimeZone

    public init(text: String, created: Date = Platform.current.clock.now, timeZone: TimeZone = .current) {
        self.text = text
        self.created = created
        self.timeZone = timeZone
    }

    public var title: String {
        String(text[..<(text.firstIndex(where: \.isNewline) ?? text.endIndex)])
    }

    public var body: String {
        guard let end = text.firstIndex(where: \.isNewline) else { return "" }
        return String(text[text.index(after: end)...])
    }
}

public struct SavedNoteRef: Equatable, Sendable {
    public var id: String?
    public var title: String
    public var destinationName: String?

    public init(id: String?, title: String, destinationName: String? = nil) {
        self.id = id
        self.title = title
        self.destinationName = destinationName
    }
}

public enum NoteError: Error, LocalizedError, Equatable, Sendable {
    case folderMissing(path: String)
    case notionUnauthorized
    case notionNotShared
    case notionBusy
    case notionRefused(code: String)
    case notionRefusedHTTP(status: Int)
    case notionDatabaseRefused
    case notionTrouble(status: Int)
    case offline
    case notionTimedOut(seconds: Int)
    case notionNotSetUp
    case notNotionLink

    public var errorDescription: String? { message(language: "en") }

    public func message(language: String) -> String {
        let t = InterfaceWords(language: language)
        switch self {
        case .folderMissing:
            return t.tr("笔记文件夹不在了：在设置里重新选择", "The notes folder is gone: choose it again in Settings")
        case .notionUnauthorized:
            return t.tr("Notion 令牌无效：在设置 → 笔记里粘贴新的", "The Notion token isn't valid: paste a new one in Settings → Notes")
        case .notionNotShared:
            return t.tr(
                "这个 Notion 页面没有分享给你的集成：··· → 连接",
                "The Notion page isn't shared with your integration: ··· → Connections")
        case .notionBusy:
            return t.tr("Notion 正忙：稍后再试", "Notion is busy: try again in a moment")
        case let .notionRefused(code):
            return t.tr("Notion 没有接受这条笔记（\(code)）", "Notion refused the note (\(code))")
        case let .notionRefusedHTTP(status):
            return Self.notionRefused(code: "HTTP \(status)").message(language: language)
        case .notionDatabaseRefused:
            return t.tr(
                "Notion 没有接受这条笔记：打开设置 → 笔记，按「测试」",
                "Notion refused the note: open Settings → Notes and press Test")
        case let .notionTrouble(status):
            return t.tr("Notion 出了问题（HTTP \(status)）", "Notion is having trouble (HTTP \(status))")
        case .offline:
            return t.tr("没有联网：没有存到 Notion", "Offline: not saved to Notion")
        case let .notionTimedOut(seconds):
            return t.tr("Notion \(seconds) 秒内没有回应", "Notion didn't answer within \(seconds) s")
        case .notionNotSetUp:
            return t.tr("Notion 还没设置好：设置 → 笔记", "Notion isn't set up: Settings → Notes")
        case .notNotionLink:
            return t.tr("不是 Notion 链接", "Not a Notion link")
        }
    }

    public var needsTheUser: Bool {
        switch self {
        case .folderMissing, .notionUnauthorized, .notionNotShared, .notionNotSetUp, .notNotionLink, .notionDatabaseRefused:
            return true
        case .notionBusy, .notionRefused, .notionRefusedHTTP, .notionTrouble, .offline, .notionTimedOut: return false
        }
    }
}

public struct NoteSettings: Codable, Equatable, Sendable {
    public enum Destination: String, Codable, CaseIterable, Sendable {
        case notes, folder, notion
    }

    public var destination: Destination
    public var folder: String?
    public var notion: NotionTarget?

    public init(destination: Destination = .notes, folder: String? = nil, notion: NotionTarget? = nil) {
        self.destination = destination
        self.folder = folder
        self.notion = notion
    }

    public var folderURL: URL? {
        guard let path = folder?.trimmingCharacters(in: .whitespacesAndNewlines), !path.isEmpty else { return nil }
        return URL(fileURLWithPath: (path as NSString).expandingTildeInPath, isDirectory: true)
    }

    public func withoutNotesApp(keptIn folder: URL) -> NoteSettings {
        guard destination == .notes || destination == .folder && folderURL == nil else { return self }
        return NoteSettings(destination: .folder, folder: folderURL == nil ? folder.path : self.folder, notion: notion)
    }

    enum CodingKeys: String, CodingKey { case destination, folder, notion }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        destination =
            (try? c.decodeIfPresent(String.self, forKey: .destination)).flatMap { $0 }.flatMap(Destination.init(rawValue:))
            ?? .notes
        folder = (try? c.decodeIfPresent(String.self, forKey: .folder)).flatMap { $0 }
        notion = (try? c.decodeIfPresent(NotionTarget.self, forKey: .notion)).flatMap { $0 }
    }

    public func encode(to encoder: Encoder) throws {
        var c = encoder.container(keyedBy: CodingKeys.self)
        try c.encode(destination, forKey: .destination)
        try c.encodeIfPresent(folder, forKey: .folder)
        try c.encodeIfPresent(notion, forKey: .notion)
    }
}

public enum NoteDestinations {
    public static func make(
        _ settings: NoteSettings, system: any NoteDestination,
        session: URLSession = NotionAPI.session,
        token: @escaping @Sendable () -> String? = { NotionAPI.loadToken() }
    ) -> any NoteDestination {
        switch settings.destination {
        case .notes:
            return system
        case .folder:
            guard let folder = settings.folderURL else { return system }
            return MarkdownFolderDestination(folder: folder)
        case .notion:
            return NotionDestination(target: settings.notion, token: token, session: session)
        }
    }

    public static func openURL(forSaved id: String, folder: URL?) -> URL? {
        guard let url = URL(string: id), let scheme = url.scheme?.lowercased() else {
            log.notice("not opening a saved note: no scheme")
            return nil
        }
        switch scheme {
        case "x-coredata":
            return nil
        case "file":
            guard let folder, let file = MarkdownFolderDestination.openableFile(url, in: folder) else {
                log.notice("not opening a saved note: a file that isn't a Markdown file in the notes folder")
                return nil
            }
            let opened = MarkdownFolderDestination.openURL(for: url.standardizedFileURL)
            return opened.isFileURL ? file : opened
        case "https":
            guard NotionLink.isPage(url) else {
                log.notice("not opening a saved note: an https link that isn't Notion's")
                return nil
            }
            return url
        default:
            log.notice("not opening a saved note: its scheme is \(String(scheme.prefix(20)))")
            return nil
        }
    }

    static let log = CoreLog(subsystem: "com.allinoneime.inputmethod.AllInOneIME", category: "notes")
}

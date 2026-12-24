import Foundation
#if canImport(FoundationNetworking)
import FoundationNetworking
#endif

public struct NotionTarget: Codable, Equatable, Sendable {
    public enum Kind: String, Codable, Sendable {
        case page, database
    }

    public var id: String
    public var kind: Kind
    public var dataSource: String?
    public var titleProperty: String?
    public var titlePropertyID: String?
    public var title: String?

    public init(id: String, kind: Kind, dataSource: String? = nil, titleProperty: String? = nil, titlePropertyID: String? = nil,
                title: String? = nil) {
        self.id = id
        self.kind = kind
        self.dataSource = dataSource
        self.titleProperty = titleProperty
        self.titlePropertyID = titlePropertyID
        self.title = title
    }

    enum CodingKeys: String, CodingKey {
        case id, kind, dataSource, titleProperty, titlePropertyID = "titlePropertyId", title
    }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        guard let id = NotionLink.uuid(try c.decode(String.self, forKey: .id)) else {
            throw DecodingError.dataCorruptedError(forKey: .id, in: c, debugDescription: "not a UUID")
        }
        self.id = id
        kind = try c.decode(Kind.self, forKey: .kind)
        dataSource = (try? c.decodeIfPresent(String.self, forKey: .dataSource)).flatMap { $0 }.flatMap(NotionLink.uuid)
        titleProperty = (try? c.decodeIfPresent(String.self, forKey: .titleProperty)).flatMap { $0 }
        titlePropertyID = (try? c.decodeIfPresent(String.self, forKey: .titlePropertyID)).flatMap { $0 }
        title = (try? c.decodeIfPresent(String.self, forKey: .title)).flatMap { $0 }
    }

    public func label(language: String) -> String {
        let t = InterfaceWords(language: language)
        let name = title.flatMap { $0.isEmpty ? nil : $0 } ?? String(id.prefix(8))
        return "“" + name + "”" + (kind == .database ? t.tr("（数据库）", " (database)") : t.tr("（页面）", " (page)"))
    }
}

public struct NotionDestination: NoteDestination {
    public let target: NotionTarget?
    private let token: @Sendable () -> String?
    private let session: URLSession

    public init(target: NotionTarget?, token: String?, session: URLSession = NotionAPI.session) {
        self.init(target: target, token: { token }, session: session)
    }

    public init(target: NotionTarget?, token: @escaping @Sendable () -> String?, session: URLSession = NotionAPI.session) {
        self.target = target
        self.token = token
        self.session = session
    }

    public var name: String { "Notion" }
    public var leavesDevice: Bool { true }

    private func setUp() throws -> (NotionTarget, String) {
        let token = token()?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        guard let target, !token.isEmpty else { throw NoteError.notionNotSetUp }
        return (target, token)
    }

    public func save(_ draft: NoteDraft) async throws -> SavedNoteRef {
        let (target, token) = try setUp()
        let request = try NotionFormat.request(for: draft, to: target, token: token)
        let (status, body) = try await NotionAPI.send(request, session: session)
        guard (200..<300).contains(status) else {
            if status == 400, target.kind == .database { throw NoteError.notionDatabaseRefused }
            throw NotionAPI.error(status: status, body: body, token: token)
        }
        let page = (try? OutsideJSON.object(with: body)) as? [String: Any]
        let url = (page?["url"] as? String).flatMap { URL(string: $0).map(NotionLink.isPage) == true ? $0 : nil }
        return SavedNoteRef(id: url, title: draft.title)
    }

    public func check() async throws -> String {
        let (target, token) = try setUp()
        return try await NotionAPI.resolve(target.id, token: token, session: session).label(language: "en")
    }
}

public enum NotionLink {
    public static func id(from link: String) -> String? {
        let text = link.trimmingCharacters(in: .whitespacesAndNewlines)
        guard let components = URLComponents(string: text), let scheme = components.scheme?.lowercased(),
              scheme == "https" || scheme == "http", let host = components.host?.lowercased(),
              ["notion.so", "notion.site"].contains(where: { host == $0 || host.hasSuffix("." + $0) })
                || ["notion.com", "www.notion.com", "app.notion.com"].contains(host) else { return nil }
        var runs: [String] = [], run = ""
        for character in components.path {
            if isHex(character) || character == "-" {
                run.append(character)
            } else if !run.isEmpty {
                runs.append(run)
                run = ""
            }
        }
        if !run.isEmpty { runs.append(run) }
        for run in runs.reversed() {
            let hex = run.filter(isHex)
            guard hex.count >= 32 else { continue }
            return dashed(String(hex.suffix(32)).lowercased())
        }
        return nil
    }

    private static func isHex(_ c: Character) -> Bool { c.isASCII && c.isHexDigit }

    public static func uuid(_ text: String) -> String? {
        let lower = text.lowercased()
        let hex = lower.filter { $0 != "-" }
        guard hex.count == 32, hex.allSatisfy(isHex) else { return nil }
        let uuid = dashed(hex)
        return lower.contains("-") && lower != uuid ? nil : uuid
    }

    public static func isPage(_ url: URL) -> Bool {
        guard url.scheme?.lowercased() == "https", let host = url.host?.lowercased(), url.user == nil, url.password == nil,
              url.port == nil || url.port == 443 else { return false }
        return host == "notion.so" || host.hasSuffix(".notion.so") || host.hasSuffix(".notion.site")
    }

    static func dashed(_ hex: String) -> String {
        let h = Array(hex)
        return [0..<8, 8..<12, 12..<16, 16..<20, 20..<32].map { String(h[$0]) }.joined(separator: "-")
    }
}

public enum NotionFormat {
    public static let maxText = 2000
    public static let maxPieces = 100
    public static let maxBlocks = 100

    public static func pieces(_ text: String) -> [String] {
        var out: [String] = [], piece = "", units = 0
        for character in text {
            let size = character.utf16.count
            if units + size > maxText, !piece.isEmpty {
                out.append(piece)
                (piece, units) = ("", 0)
            }
            piece.append(character)
            units += size
        }
        if !piece.isEmpty { out.append(piece) }
        return out
    }

    public static func paragraphs(_ body: String) -> [String] {
        let lines = body.replacingOccurrences(of: "\r\n", with: "\n").replacingOccurrences(of: "\r", with: "\n")
            .split(separator: "\n", omittingEmptySubsequences: false)
        var out: [String] = [], current: [Substring] = []
        for line in lines {
            if line.trimmingCharacters(in: .whitespaces).isEmpty {
                if !current.isEmpty { out.append(current.joined(separator: "\n")) }
                current = []
            } else {
                current.append(line)
            }
        }
        if !current.isEmpty { out.append(current.joined(separator: "\n")) }
        return out
    }

    public static func blocks(_ body: String) -> [[String]] {
        let paragraphs = paragraphs(body)
        guard !paragraphs.isEmpty else { return [] }
        let size = (paragraphs.count + maxBlocks - 1) / maxBlocks
        let grouped = stride(from: 0, to: paragraphs.count, by: size).map {
            paragraphs[$0..<min($0 + size, paragraphs.count)].joined(separator: "\n\n")
        }
        let blocks = grouped.flatMap { chunked(pieces($0)) }
        if blocks.count <= maxBlocks { return blocks }
        let all = grouped.flatMap(pieces)
        let perBlock = (all.count + maxBlocks - 1) / maxBlocks
        return stride(from: 0, to: all.count, by: perBlock).map { Array(all[$0..<min($0 + perBlock, all.count)]) }
    }

    private static func chunked(_ pieces: [String]) -> [[String]] {
        stride(from: 0, to: pieces.count, by: maxPieces).map { Array(pieces[$0..<min($0 + maxPieces, pieces.count)]) }
    }

    public static func request(for draft: NoteDraft, to target: NotionTarget, token: String,
                               timeout: TimeInterval = NotionAPI.saveTimeout) throws -> URLRequest {
        let parent: [String: String]
        let titleName: String
        guard let id = NotionLink.uuid(target.id) else { throw NoteError.notionNotSetUp }
        switch target.kind {
        case .page:
            parent = ["type": "page_id", "page_id": id]
            titleName = "title"
        case .database:
            let property = target.titlePropertyID.flatMap { $0.isEmpty ? nil : $0 } ?? target.titleProperty
            guard let source = target.dataSource.flatMap(NotionLink.uuid), let property, !property.isEmpty else {
                throw NoteError.notionNotSetUp
            }
            parent = ["type": "data_source_id", "data_source_id": source]
            titleName = property
        }
        let children = blocks(draft.body).map { Block(paragraph: Paragraph(richText: $0.map(RichText.init))) }
        let page = PageRequest(parent: parent, properties: [titleName: TitleProperty(title: pieces(draft.title).map(RichText.init))],
                               children: children.isEmpty ? nil : children)
        var request = NotionAPI.request("POST", "pages", token: token, timeout: timeout)
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.withoutEscapingSlashes]
        request.httpBody = try encoder.encode(page)
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        return request
    }

    private struct PageRequest: Encodable {
        var parent: [String: String]
        var properties: [String: TitleProperty]
        var children: [Block]?
    }

    private struct TitleProperty: Encodable {
        var title: [RichText]
    }

    private struct RichText: Encodable {
        struct Content: Encodable { var content: String }
        var type = "text"
        var text: Content

        init(_ content: String) { text = Content(content: content) }
    }

    private struct Paragraph: Encodable {
        var richText: [RichText]
        enum CodingKeys: String, CodingKey { case richText = "rich_text" }
    }

    private struct Block: Encodable {
        var object = "block"
        var type = "paragraph"
        var paragraph: Paragraph
    }
}

public enum NotionAPI {
    public static let version = "2025-09-03"
    public static let host = "api.notion.com"
    public static let integrationsPage = URL(string: "https://www.notion.so/profile/integrations")!
    public static let saveTimeout: TimeInterval = 15
    public static let checkTimeout: TimeInterval = 10
    static let maxBytes = 4 << 20

    public static let keyAccount = "notion"
    public static let keyLabel = "AllInOneIME: Notion"

    public static func loadToken() -> String? { APIKeys.load(account: keyAccount, variables: []) }

    public static func saveToken(_ token: String) throws {
        try APIKeys.save(token, account: keyAccount, label: keyLabel, host: host)
    }

    public static func removeToken() throws { try APIKeys.remove(account: keyAccount) }

    public static let session: URLSession = {
        let configuration = URLSessionConfiguration.ephemeral
        configuration.urlCache = nil
        configuration.requestCachePolicy = .reloadIgnoringLocalAndRemoteCacheData
        configuration.httpCookieStorage = nil
        configuration.httpShouldSetCookies = false
        configuration.urlCredentialStorage = nil
        configuration.timeoutIntervalForResource = 20
        return URLSession(configuration: configuration)
    }()

    static func request(_ method: String, _ path: String, token: String, timeout: TimeInterval) -> URLRequest {
        var request = URLRequest(url: URL(string: "https://\(host)/v1/\(path)")!, timeoutInterval: timeout)
        request.httpMethod = method
        request.setValue("Bearer \(token)", forHTTPHeaderField: "Authorization")
        request.setValue(version, forHTTPHeaderField: "Notion-Version")
        return request
    }

    static func send(_ request: URLRequest, session: URLSession) async throws -> (status: Int, body: Data) {
        guard let url = request.url, url.scheme == "https", url.host == host else { throw URLError(.badURL) }
        do {
            let (bytes, response) = try await HTTPStream.bytes(for: request, session: session, redirect: { _ in nil })
            guard let http = response as? HTTPURLResponse else { throw NoteError.notionTrouble(status: 0) }
            var body = Data()
            for try await byte in bytes {
                body.append(byte)
                if body.count > maxBytes { throw NoteError.notionTrouble(status: http.statusCode) }
            }
            return (http.statusCode, body)
        } catch let error as URLError {
            switch error.code {
            case .notConnectedToInternet, .networkConnectionLost, .cannotFindHost, .cannotConnectToHost, .dnsLookupFailed,
                 .dataNotAllowed, .internationalRoamingOff:
                throw NoteError.offline
            case .timedOut:
                throw NoteError.notionTimedOut(seconds: Int(request.timeoutInterval.rounded()))
            default:
                throw error
            }
        }
    }

    public static func error(status: Int, body: Data, token: String? = nil) -> NoteError {
        switch status {
        case 401: return .notionUnauthorized
        case 403, 404: return .notionNotShared
        case 429: return .notionBusy
        case 400..<500:
            let answer = (try? OutsideJSON.object(with: body)) as? [String: Any]
            guard let code = answer?["code"] as? String, !code.isEmpty else { return .notionRefusedHTTP(status: status) }
            return .notionRefused(code: String(CredentialMask(token).masked(code).prefix(60)))
        default: return .notionTrouble(status: status)
        }
    }

    public static func resolve(_ id: String, token: String, session: URLSession = NotionAPI.session) async throws -> NotionTarget {
        let token = token.trimmingCharacters(in: .whitespacesAndNewlines)
        func get(_ path: String) async throws -> (status: Int, object: [String: Any]?, body: Data) {
            let (status, body) = try await send(request("GET", path, token: token, timeout: checkTimeout), session: session)
            return (status, (try? OutsideJSON.object(with: body)) as? [String: Any], body)
        }
        guard let id = NotionLink.uuid(id) else { throw NoteError.notNotionLink }
        func answered(_ value: Any?, or fallback: String?, status: Int) throws -> String {
            guard let value else {
                if let fallback { return fallback }
                throw NoteError.notionTrouble(status: status)
            }
            guard let text = value as? String, let uuid = NotionLink.uuid(text) else { throw NoteError.notionTrouble(status: status) }
            return uuid
        }
        let page = try await get("pages/\(id)")
        if page.status == 200 {
            let properties = page.object?["properties"] as? [String: Any] ?? [:]
            let title = properties.values.lazy.compactMap { $0 as? [String: Any] }.first { $0["type"] as? String == "title" }
                .map { plainText($0["title"]) }
            return NotionTarget(id: try answered(page.object?["id"], or: id, status: page.status), kind: .page, title: title)
        }
        guard page.status == 404 || page.status == 400 else { throw error(status: page.status, body: page.body, token: token) }
        let database = try await get("databases/\(id)")
        guard database.status == 200 else { throw error(status: database.status, body: database.body, token: token) }
        let sources = database.object?["data_sources"] as? [[String: Any]] ?? []
        let source = try answered(sources.first?["id"], or: nil, status: database.status)
        let dataSource = try await get("data_sources/\(source)")
        guard dataSource.status == 200 else { throw error(status: dataSource.status, body: dataSource.body, token: token) }
        let properties = dataSource.object?["properties"] as? [String: Any] ?? [:]
        guard let (name, property) = properties.first(where: { ($0.value as? [String: Any])?["type"] as? String == "title" })
        else { throw NoteError.notionTrouble(status: dataSource.status) }
        let titleProperty = ((property as? [String: Any])?["name"] as? String).flatMap { $0.isEmpty ? nil : $0 } ?? name
        let titlePropertyID = ((property as? [String: Any])?["id"] as? String).flatMap { $0.isEmpty ? nil : String($0.prefix(100)) }
        return NotionTarget(id: try answered(database.object?["id"], or: id, status: database.status), kind: .database,
                            dataSource: source, titleProperty: titleProperty, titlePropertyID: titlePropertyID,
                            title: plainText(database.object?["title"]))
    }

    static func plainText(_ value: Any?) -> String {
        ((value as? [[String: Any]]) ?? []).map { piece in
            piece["plain_text"] as? String ?? ((piece["text"] as? [String: Any])?["content"] as? String ?? "")
        }.joined()
    }
}

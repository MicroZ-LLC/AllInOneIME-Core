#if canImport(FoundationNetworking)
import FoundationNetworking
#endif
import Foundation
import Testing
import AllInOneIMETestSupport
@testable import AllInOneIMECore

fileprivate let ndAt = KeyEvent(keyCode: 0x13, characters: "@", charactersIgnoringModifiers: "@", modifiers: .shift)

fileprivate enum ND {
    static let shanghai = TimeZone(identifier: "Asia/Shanghai")!

    static var created: Date {
        var parts = DateComponents(year: 2026, month: 10, day: 17, hour: 14, minute: 3, second: 0)
        parts.timeZone = shanghai
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = shanghai
        return calendar.date(from: parts)!
    }

    static func draft(_ text: String) -> NoteDraft { NoteDraft(text: text, created: created, timeZone: shanghai) }

    static func tempFolder(_ name: String = "Inbox") throws -> URL {
        let root = FileManager.default.temporaryDirectory
            .appendingPathComponent("note-dest-acceptance-\(UUID().uuidString)", isDirectory: true)
        let folder = root.appendingPathComponent(name, isDirectory: true)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        return folder
    }

    static func files(_ folder: URL) -> Set<String> {
        Set((try? FileManager.default.contentsOfDirectory(atPath: folder.path)) ?? [])
    }

    static func samePath(_ a: URL, _ b: URL) -> Bool {
        a.resolvingSymlinksInPath().standardizedFileURL.path == b.resolvingSymlinksInPath().standardizedFileURL.path
    }

    static func english(_ error: Error) -> String? { (error as? NoteError)?.message(language: "en") }

    static func decode(_ json: String) throws -> Config { try JSONDecoder().decode(Config.self, from: Data(json.utf8)) }

    static let pageID = "0123456789abcdef0123456789abcdef"
    static let pageUUID = "01234567-89ab-cdef-0123-456789abcdef"
    static let databaseUUID = "fedcba98-7654-3210-fedc-ba9876543210"
    static let dataSourceUUID = "11112222-3333-4444-5555-666677778888"

    static func pageSettings() throws -> NoteSettings {
        try decode(#"{"notes":{"destination":"notion","notion":{"id":"\#(pageUUID)","kind":"page","title":"Journal"}}}"#).notes
    }

    static func databaseSettings() throws -> NoteSettings {
        try decode(#"""
            {"notes":{"destination":"notion","notion":{"id":"\#(databaseUUID)","kind":"database","dataSource":"\#(dataSourceUUID)",
            "titleProperty":"Task name","title":"Inbox"}}}
            """#).notes
    }

    static func noteComposer(_ text: String) -> Composer {
        let c = Composer(engine: FakeEngine(), actionKey: .enter)
        c.messages = .english
        c.setInputMode(.english)
        for ch in "@note " + text {
            _ = c.handleKeyDown(ch == "@" ? ndAt : ch == " " ? spaceKey : k(String(ch)))
        }
        return c
    }

    static func saves(_ effects: [Composer.Effect]) -> [String] {
        effects.compactMap { if case let .saveNote(text) = $0 { return text } else { return nil } }
    }

    static func notices(_ effects: [Composer.Effect]) -> [String] {
        effects.compactMap { if case let .notice(text) = $0 { return text } else { return nil } }
    }

    static func json(_ data: Data?) -> [String: Any] {
        guard let data, let object = try? JSONSerialization.jsonObject(with: data) as? [String: Any] else { return [:] }
        return object
    }

    static func contents(_ richText: Any?) -> [String] {
        ((richText as? [[String: Any]]) ?? []).compactMap { ($0["text"] as? [String: Any])?["content"] as? String }
    }

    static func paragraphs(_ body: [String: Any]) -> [[String]] {
        ((body["children"] as? [[String: Any]]) ?? []).map { block in
            #expect(block["type"] as? String == "paragraph", "a block that isn't a paragraph: \(block)")
            return contents((block["paragraph"] as? [String: Any])?["rich_text"])
        }
    }

    static func titleProperty(_ body: [String: Any]) -> (name: String, text: String)? {
        guard let properties = body["properties"] as? [String: Any], properties.count == 1,
              let (name, value) = properties.first, let property = value as? [String: Any] else { return nil }
        return (name, contents(property["title"]).joined())
    }

    static func noWhitespace(_ text: String) -> String { String(text.unicodeScalars.filter { !CharacterSet.whitespacesAndNewlines.contains($0) }.map(Character.init)) }
}

fileprivate final class NDFakeSystemNotes: NoteDestination, @unchecked Sendable {
    struct Failed: Error {}
    let name = "Notes"
    let leavesDevice = false
    private let lock = NSLock()
    private var drafts: [String] = []
    let fails: Bool

    init(fails: Bool = false) { self.fails = fails }

    var saved: [String] { lock.lock(); defer { lock.unlock() }; return drafts }

    func save(_ draft: NoteDraft) async throws -> SavedNoteRef {
        if fails { throw Failed() }
        let count = record(draft.text)
        return SavedNoteRef(id: "x-coredata://FAKE/ICNote/p\(count)", title: NotesFormat.title(of: draft.text))
    }

    private func record(_ text: String) -> Int {
        lock.lock(); defer { lock.unlock() }
        drafts.append(text)
        return drafts.count
    }

    func check() async throws -> String { "✓" }
}

fileprivate enum NDReply: Sendable {
    case json(Int, String)
    case fail(URLError.Code)
}

fileprivate struct NDSeen: Sendable {
    var method: String
    var url: String
    var path: String
    var authorization: String?
    var version: String?
    var timeout: TimeInterval
    var body: Data?
}

fileprivate final class NDRoutes: @unchecked Sendable {
    static let shared = NDRoutes()
    private let lock = NSLock()
    private var handlers: [String: @Sendable (NDSeen) -> NDReply] = [:]
    private var seen: [String: [NDSeen]] = [:]

    func serve(_ token: String, _ handler: @escaping @Sendable (NDSeen) -> NDReply) {
        lock.lock(); defer { lock.unlock() }
        handlers[token] = handler
        seen[token] = []
    }

    func take(_ request: NDSeen) -> NDReply {
        let token = request.authorization.map { $0.hasPrefix("Bearer ") ? String($0.dropFirst(7)) : $0 } ?? "(none)"
        lock.lock(); defer { lock.unlock() }
        seen[token, default: []].append(request)
        return handlers[token]?(request) ?? .fail(.cannotFindHost)
    }

    func requests(_ token: String) -> [NDSeen] {
        lock.lock(); defer { lock.unlock() }
        return seen[token] ?? []
    }
}

fileprivate final class NDNotionStub: URLProtocol, @unchecked Sendable {
    static func session() -> URLSession {
        let configuration = URLSessionConfiguration.ephemeral
        configuration.protocolClasses = [NDNotionStub.self]
        return URLSession(configuration: configuration)
    }

    static func token(_ handler: @escaping @Sendable (NDSeen) -> NDReply) -> String {
        let token = "secret_nd_" + UUID().uuidString.replacingOccurrences(of: "-", with: "")
        NDRoutes.shared.serve(token, handler)
        return token
    }

    override class func canInit(with request: URLRequest) -> Bool { true }
    override class func canonicalRequest(for request: URLRequest) -> URLRequest { request }

    static func body(of request: URLRequest) -> Data? {
        if let data = request.httpBody { return data }
        guard let stream = request.httpBodyStream else { return nil }
        stream.open()
        defer { stream.close() }
        var data = Data()
        var buffer = [UInt8](repeating: 0, count: 64 * 1024)
        while true {
            let n = stream.read(&buffer, maxLength: buffer.count)
            if n <= 0 { break }
            data.append(buffer, count: n)
        }
        return data
    }

    override func startLoading() {
        let request = self.request
        guard let url = request.url else {
            client?.urlProtocol(self, didFailWithError: URLError(.badURL))
            return
        }
        let seen = NDSeen(method: request.httpMethod ?? "GET", url: url.absoluteString, path: url.path,
                          authorization: request.value(forHTTPHeaderField: "Authorization"),
                          version: request.value(forHTTPHeaderField: "Notion-Version"),
                          timeout: request.timeoutInterval, body: Self.body(of: request))
        switch NDRoutes.shared.take(seen) {
        case let .fail(code):
            client?.urlProtocol(self, didFailWithError: URLError(code))
        case let .json(status, text):
            let response = HTTPURLResponse(url: url, statusCode: status, httpVersion: "HTTP/1.1",
                                           headerFields: ["Content-Type": "application/json"])!
            client?.urlProtocol(self, didReceive: response, cacheStoragePolicy: .notAllowed)
            client?.urlProtocol(self, didLoad: Data(text.utf8))
            client?.urlProtocolDidFinishLoading(self)
        }
    }

    override func stopLoading() {}
}

fileprivate enum NDNotion {
    static func error(_ status: Int, _ code: String) -> NDReply {
        .json(status, #"{"object":"error","status":\#(status),"code":"\#(code)","message":"stubbed"}"#)
    }

    static let createdURL = "https://www.notion.so/Groceries-99998888777766665555444433332222"

    static let created = NDReply.json(200, #"""
        {"object":"page","id":"99998888-7777-6666-5555-444433332222","url":"\#(createdURL)",
         "parent":{"type":"page_id","page_id":"\#(ND.pageUUID)"},"properties":{}}
        """#)

    static let page = NDReply.json(200, #"""
        {"object":"page","id":"\#(ND.pageUUID)","url":"https://www.notion.so/Journal-\#(ND.pageID)",
         "parent":{"type":"workspace","workspace":true},
         "properties":{"title":{"id":"title","type":"title","title":[{"type":"text","text":{"content":"Journal"},"plain_text":"Journal"}]}}}
        """#)

    static let database = NDReply.json(200, #"""
        {"object":"database","id":"\#(ND.databaseUUID)",
         "title":[{"type":"text","text":{"content":"Inbox"},"plain_text":"Inbox"}],
         "data_sources":[{"id":"\#(ND.dataSourceUUID)","name":"Inbox"}]}
        """#)

    static let dataSource = NDReply.json(200, #"""
        {"object":"data_source","id":"\#(ND.dataSourceUUID)",
         "title":[{"type":"text","text":{"content":"Inbox"},"plain_text":"Inbox"}],
         "properties":{"Status":{"id":"a%3Ab","name":"Status","type":"select","select":{"options":[]}},
                       "Task name":{"id":"title","name":"Task name","type":"title","title":{}},
                       "Due":{"id":"c%3Ad","name":"Due","type":"date","date":{}}}}
        """#)
}

struct NoteDestinationsAcceptanceTests {

    @Test func s1_defaultSavesToNotesAndUnknownFallsBack() async throws {
        #expect(Config.default.notes.destination == .notes)
        #expect(try ND.decode("{}").notes.destination == .notes)
        #expect(try ND.decode(#"{"notes":{"destination":"evernote","folder":"~/Vault/Inbox"}}"#).notes.destination == .notes)
        let folder = try ND.decode(#"{"notes":{"destination":"folder","folder":"~/Vault/Inbox"}}"#).notes
        #expect(folder.destination == .folder && folder.folder == "~/Vault/Inbox")
        #expect(try ND.pageSettings().destination == .notion)

        let encoder = JSONEncoder()
        let plain = ND.json(try encoder.encode(Config.default))
        #expect(plain["notes"] == nil, "the default notes setting was written: \(String(describing: plain["notes"]))")
        var changed = Config.default
        changed.notes.destination = .folder
        changed.notes.folder = "~/Vault/Inbox"
        let written = ND.json(try encoder.encode(changed))["notes"] as? [String: Any]
        #expect(written?["destination"] as? String == "folder" && written?["folder"] as? String == "~/Vault/Inbox")
        let back = try JSONDecoder().decode(Config.self, from: try encoder.encode(changed)).notes
        #expect(back.destination == .folder && back.folder == "~/Vault/Inbox")

        let unknown = try ND.decode(#"{"notes":{"destination":"evernote"}}"#).notes
        for settings in [Config.default.notes, unknown] {
            let system = NDFakeSystemNotes()
            let destination = NoteDestinations.make(settings, system: system)
            #expect(destination.name == "Notes" && !destination.leavesDevice)
            let ref = try await destination.save(ND.draft("Buy milk\nand eggs"))
            #expect(system.saved == ["Buy milk\nand eggs"])
            #expect(ref.id?.hasPrefix("x-coredata:") == true)
        }
    }

    @Test func s2_notionLinkID() {
        let id = ND.pageUUID
        #expect(NotionLink.id(from: "https://www.notion.so/myteam/Inbox-\(ND.pageID)") == id)
        #expect(NotionLink.id(from: "https://www.notion.so/Inbox-\(ND.pageID)") == id)
        #expect(NotionLink.id(from: "https://www.notion.so/myteam/\(ND.pageID)?v=fedcba9876543210fedcba9876543210") == id)
        #expect(NotionLink.id(from: "https://www.notion.so/myteam/Tasks-\(ND.pageID)?v=aaaabbbbccccddddeeeeffff00001111&p=fedcba9876543210fedcba9876543210&pm=s") == id)
        #expect(NotionLink.id(from: "https://www.notion.so/\(ND.pageID)?p=fedcba9876543210fedcba9876543210") == id)
        #expect(NotionLink.id(from: "https://www.notion.so/myteam/Inbox-\(ND.pageUUID)") == id)
        #expect(NotionLink.id(from: "https://www.notion.so/\(ND.pageUUID)") == id)
        #expect(NotionLink.id(from: "https://myteam.notion.site/Inbox-\(ND.pageID)") == id)
        #expect(NotionLink.id(from: "https://example.com/Inbox-\(ND.pageID)") == nil)
        #expect(NotionLink.id(from: "https://notion.so.example.com/Inbox-\(ND.pageID)") == nil)
        #expect(NotionLink.id(from: "https://www.notion.so/myteam/Inbox") == nil)
        #expect(NotionLink.id(from: "not a link") == nil)
        #expect(NotionLink.id(from: "") == nil)
    }

    @Test func s3_fileNames() {
        typealias M = MarkdownFolderDestination
        #expect(M.fileName(for: ND.draft("Meeting: Q3/plan\nagenda"), existing: []) == "Meeting- Q3-plan.md")
        #expect(M.fileName(for: ND.draft("CON"), existing: []) == "CON_.md")
        #expect(M.fileName(for: ND.draft(#"a/b\c:d*e?f"g<h>i|j#k^l[m]n"#), existing: []) == "a-b-c-d-e-f-g-h-i-j-k-l-m-n.md")
        #expect(M.fileName(for: ND.draft("tab\there"), existing: []) == "tab-here.md")
        #expect(M.fileName(for: ND.draft(". hidden note. "), existing: []) == "hidden note.md")
        #expect(M.fileName(for: ND.draft("..."), existing: []) == "Note 2026-10-17 1403.md")

        let chinese = M.fileName(for: ND.draft(String(repeating: "笔记", count: 50)), existing: [])
        #expect(chinese.utf8.count <= 255, "\(chinese.utf8.count) bytes")
        #expect(chinese.hasSuffix(".md") && chinese.hasPrefix(String(repeating: "笔记", count: 20)))

        let draft = ND.draft("Meeting: Q3/plan")
        #expect(M.fileName(for: draft, existing: ["Meeting- Q3-plan.md"]) == "Meeting- Q3-plan 2.md")
        #expect(M.fileName(for: draft, existing: ["Meeting- Q3-plan.md", "Meeting- Q3-plan 2.md"]) == "Meeting- Q3-plan 3.md")
        #expect(M.fileName(for: draft, existing: ["Other.md", "Meeting- Q3-plan 2.md"]) == "Meeting- Q3-plan.md")
        let taken = M.fileName(for: ND.draft(String(repeating: "笔记", count: 50)), existing: [chinese])
        #expect(taken != chinese && taken.utf8.count <= 255 && taken.hasSuffix(" 2.md"))
    }

    @Test func s4_documentIsFrontMatterThenTheTextAsTyped() throws {
        let text = "Groceries: #weekly\r\nmilk  and [eggs]\r\n\r\n  bread\r\n"
        let document = MarkdownFolderDestination.document(for: ND.draft(text))
        #expect(!document.unicodeScalars.contains("\r"))
        #expect(document.hasPrefix("---\n"), "\(document)")
        let afterOpening = document.dropFirst(4)
        let close = try #require(afterOpening.range(of: "\n---\n"), "no closing --- line: \(document)")
        let front = afterOpening[..<close.lowerBound]
        var rest = String(afterOpening[close.upperBound...])
        if rest.hasPrefix("\n") { rest.removeFirst() }
        #expect(rest == "Groceries: #weekly\nmilk  and [eggs]\n\n  bread\n")

        let created = try #require(front.split(separator: "\n").first { $0.hasPrefix("created:") }, "no created: line in \(front)")
        let value = created.dropFirst("created:".count).trimmingCharacters(in: .whitespaces)
            .trimmingCharacters(in: CharacterSet(charactersIn: "\"'"))
        #expect(value.hasSuffix("+08:00"), "\(value)")
        let plain = ISO8601DateFormatter()
        let fractional = ISO8601DateFormatter()
        fractional.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        let date = try #require(plain.date(from: value) ?? fractional.date(from: value), "not ISO 8601: \(value)")
        #expect(abs(date.timeIntervalSince(ND.created)) < 1)

        let lf = MarkdownFolderDestination.document(for: ND.draft("one\ntwo"))
        #expect(lf.hasSuffix("\n---\none\ntwo") || lf.hasSuffix("\n---\n\none\ntwo"), "\(lf)")
    }

    @Test func s5_saveWritesOneNewFileAndNeverOverwrites() async throws {
        let folder = try ND.tempFolder()
        let old = folder.appendingPathComponent("Hello.md")
        try Data("old content".utf8).write(to: old)
        let destination = MarkdownFolderDestination(folder: folder)
        #expect(!destination.leavesDevice)

        let before = ND.files(folder)
        let draft = ND.draft("Hello\nworld")
        let ref = try await destination.save(draft)
        let added = ND.files(folder).subtracting(before)
        #expect(added == ["Hello 2.md"], "\(added)")
        #expect(try String(contentsOf: old, encoding: .utf8) == "old content")
        let new = folder.appendingPathComponent("Hello 2.md")
        let bytes = try Data(contentsOf: new)
        let content = try #require(String(data: bytes, encoding: .utf8))
        #expect(content == MarkdownFolderDestination.document(for: draft))
        #expect(!content.unicodeScalars.contains("\r"))
        let id = try #require(ref.id)
        #expect(id.hasPrefix("file:"), "\(id)")
        #expect(URL(string: id).map { ND.samePath($0, new) } == true, "\(id)")
        #expect(ref.title == "Hello")

        _ = try await destination.save(draft)
        #expect(ND.files(folder).subtracting(before) == ["Hello 2.md", "Hello 3.md"])
        #expect(try String(contentsOf: new, encoding: .utf8) == content)
    }

    @Test func s5_missingFolderIsAnErrorAndCreatesNothing() async throws {
        let parent = try ND.tempFolder("Vault")
        let missing = parent.appendingPathComponent("Inbox", isDirectory: true)
        let destination = MarkdownFolderDestination(folder: missing)
        do {
            _ = try await destination.save(ND.draft("Hello\nworld"))
            Issue.record("a save into a missing folder went through")
        } catch {
            guard case .folderMissing? = error as? NoteError else {
                Issue.record("not .folderMissing: \(error)")
                return
            }
            #expect(ND.english(error) == "The notes folder is gone: choose it again in Settings")
        }
        #expect(!FileManager.default.fileExists(atPath: missing.path))
        #expect(ND.files(parent).isEmpty)
    }

    @Test func s6_obsidianVaultNameAndOpenURL() async throws {
        let fm = FileManager.default
        let vault = try ND.tempFolder("Vault")
        try fm.createDirectory(at: vault.appendingPathComponent(".obsidian", isDirectory: true), withIntermediateDirectories: true)
        let inbox = vault.appendingPathComponent("Daily Notes/Inbox", isDirectory: true)
        try fm.createDirectory(at: inbox, withIntermediateDirectories: true)
        let plain = try ND.tempFolder("Inbox")

        #expect(MarkdownFolderDestination.vaultRoot(of: vault).map { ND.samePath($0, vault) } == true)
        #expect(MarkdownFolderDestination.vaultRoot(of: inbox).map { ND.samePath($0, vault) } == true)
        #expect(MarkdownFolderDestination.vaultRoot(of: plain) == nil)

        #expect(MarkdownFolderDestination(folder: inbox).name == "Obsidian")
        #expect(MarkdownFolderDestination(folder: vault).name == "Obsidian")
        let plainName = MarkdownFolderDestination(folder: plain).name
        #expect(plainName.trimmingCharacters(in: CharacterSet(charactersIn: "“”")) == "Inbox", "\(plainName)")

        var settings = Config.default.notes
        settings.destination = .folder
        settings.folder = inbox.path
        #expect(NoteDestinations.make(settings, system: NDFakeSystemNotes()).name == "Obsidian")
        settings.folder = plain.path
        let made = NoteDestinations.make(settings, system: NDFakeSystemNotes())
        #expect(made.name.trimmingCharacters(in: CharacterSet(charactersIn: "“”")) == "Inbox" && !made.leavesDevice)

        let ref = try await MarkdownFolderDestination(folder: inbox).save(ND.draft("Plan & ideas\nsoon"))
        let file = try #require(ref.id.flatMap(URL.init(string:)))
        let open = MarkdownFolderDestination.openURL(for: file)
        #expect(open.absoluteString.hasPrefix("obsidian://open?path="), "\(open)")
        let path = URLComponents(url: open, resolvingAgainstBaseURL: false)?.queryItems?.first { $0.name == "path" }?.value
        #expect(path.map { ND.samePath(URL(fileURLWithPath: $0), file) } == true, "\(String(describing: path))")
        let elsewhere = try await MarkdownFolderDestination(folder: plain).save(ND.draft("Plan & ideas"))
        let plainFile = try #require(elsewhere.id.flatMap(URL.init(string:)))
        let plainOpen = MarkdownFolderDestination.openURL(for: plainFile)
        #expect(plainOpen.isFileURL && ND.samePath(plainOpen, plainFile), "\(plainOpen)")
    }

    @Test func s7_titleAndBlocks() async throws {
        let split = ND.draft("Meeting: Q3/plan #1\nmilk\neggs\n\nbread")
        #expect(split.title == "Meeting: Q3/plan #1")
        #expect(split.body == "milk\neggs\n\nbread")

        let short = try await sentPage(split.text)
        #expect(ND.titleProperty(short)?.text == "Meeting: Q3/plan #1")
        #expect(ND.paragraphs(short).map { $0.joined() } == ["milk\neggs", "bread"])

        let line = (0..<4000).map { String(format: "w%04d", $0) + " " }.joined().prefix(20_000)
        #expect(line.count == 20_000)
        let long = try await sentPage("Long one\n" + line)
        let pieces = ND.paragraphs(long).flatMap { $0 }
        #expect(!pieces.isEmpty && pieces.allSatisfy { $0.count <= 2000 }, "\(pieces.map(\.count))")
        #expect(pieces.joined() == String(line))
        #expect(ND.paragraphs(long).count <= 100)

        let paragraphs = (1...300).map { "Paragraph \($0) of the long note." }
        let many = try await sentPage("Many\n" + paragraphs.joined(separator: "\n\n"))
        let blocks = ND.paragraphs(many)
        #expect(!blocks.isEmpty && blocks.count <= 100, "\(blocks.count) blocks")
        #expect(blocks.allSatisfy { $0.allSatisfy { $0.count <= 2000 } })
        #expect(ND.noWhitespace(blocks.map { $0.joined() }.joined()) == ND.noWhitespace(paragraphs.joined()))
        #expect(ND.titleProperty(many)?.text == "Many")
    }

    private func sentPage(_ text: String) async throws -> [String: Any] {
        let token = NDNotionStub.token { _ in NDNotion.created }
        let destination = NotionDestination(target: try ND.pageSettings().notion, token: token, session: NDNotionStub.session())
        _ = try await destination.save(ND.draft(text))
        let requests = NDRoutes.shared.requests(token)
        #expect(requests.count == 1, "\(requests.count) requests for one note")
        return ND.json(requests.first?.body)
    }

    @Test func s8_requestToAPageAndToADatabase() async throws {
        let session = NDNotionStub.session()
        let pageToken = NDNotionStub.token { _ in NDNotion.created }
        let page = NotionDestination(target: try ND.pageSettings().notion, token: pageToken, session: session)
        #expect(page.name == "Notion" && page.leavesDevice)
        let ref = try await page.save(ND.draft("Groceries\nmilk"))
        #expect(ref.id == NDNotion.createdURL)
        #expect(ref.title == "Groceries")
        let sent = NDRoutes.shared.requests(pageToken)
        try #require(sent.count == 1)
        #expect(sent[0].method == "POST")
        #expect(sent[0].url == "https://api.notion.com/v1/pages")
        #expect(sent[0].authorization == "Bearer \(pageToken)")
        #expect(sent[0].version == "2025-09-03")
        #expect(sent[0].timeout == 15)
        let body = ND.json(sent[0].body)
        let parent = body["parent"] as? [String: Any]
        #expect(parent?["page_id"] as? String == ND.pageUUID, "\(String(describing: parent))")
        #expect(parent?["data_source_id"] == nil)
        let title = ND.titleProperty(body)
        #expect(title?.name == "title" && title?.text == "Groceries")
        #expect(ND.paragraphs(body).map { $0.joined() } == ["milk"])

        let rowToken = NDNotionStub.token { _ in NDNotion.created }
        let database = NotionDestination(target: try ND.databaseSettings().notion, token: rowToken, session: session)
        _ = try await database.save(ND.draft("Call the bank\nabout the card"))
        let row = NDRoutes.shared.requests(rowToken)
        try #require(row.count == 1)
        #expect(row[0].method == "POST" && row[0].url == "https://api.notion.com/v1/pages")
        #expect(row[0].authorization == "Bearer \(rowToken)" && row[0].version == "2025-09-03")
        let rowBody = ND.json(row[0].body)
        let rowParent = rowBody["parent"] as? [String: Any]
        #expect(rowParent?["data_source_id"] as? String == ND.dataSourceUUID, "\(String(describing: rowParent))")
        #expect(rowParent?["page_id"] == nil && rowParent?["database_id"] == nil)
        let rowTitle = ND.titleProperty(rowBody)
        #expect(rowTitle?.name == "Task name" && rowTitle?.text == "Call the bank")
        #expect(ND.paragraphs(rowBody).map { $0.joined() } == ["about the card"])
    }

    @Test func s9_resolvingPageDatabaseAndNotShared() async throws {
        let session = NDNotionStub.session()
        let pageToken = NDNotionStub.token { seen in
            seen.path == "/v1/pages/\(ND.pageUUID)" || seen.path == "/v1/pages/\(ND.pageID)" ? NDNotion.page : NDNotion.error(404, "object_not_found")
        }
        let page = try await NotionAPI.resolve(ND.pageUUID, token: pageToken, session: session)
        #expect(page.kind == .page && page.id == ND.pageUUID && page.title == "Journal")
        let pageRequests = NDRoutes.shared.requests(pageToken)
        #expect(pageRequests.count == 1)
        #expect(pageRequests.allSatisfy {
            $0.method == "GET" && $0.version == "2025-09-03" && $0.authorization == "Bearer \(pageToken)" && $0.timeout == 10
        })

        let databaseToken = NDNotionStub.token { seen in
            switch seen.path {
            case "/v1/databases/\(ND.databaseUUID)": return NDNotion.database
            case "/v1/data_sources/\(ND.dataSourceUUID)": return NDNotion.dataSource
            default: return NDNotion.error(404, "object_not_found")
            }
        }
        let database = try await NotionAPI.resolve(ND.databaseUUID, token: databaseToken, session: session)
        #expect(database.kind == .database && database.id == ND.databaseUUID)
        #expect(database.dataSource == ND.dataSourceUUID)
        #expect(database.titleProperty == "Task name")
        #expect(database.title == "Inbox")
        let databaseRequests = NDRoutes.shared.requests(databaseToken)
        #expect(databaseRequests.map(\.path) == ["/v1/pages/\(ND.databaseUUID)", "/v1/databases/\(ND.databaseUUID)",
                                                 "/v1/data_sources/\(ND.dataSourceUUID)"])
        #expect(databaseRequests.allSatisfy { $0.method == "GET" && $0.version == "2025-09-03" && $0.timeout == 10 })

        var config = Config.default
        config.notes.destination = .notion
        config.notes.notion = database
        let stored = try JSONDecoder().decode(Config.self, from: try JSONEncoder().encode(config)).notes
        #expect(stored.destination == .notion && stored.notion?.dataSource == ND.dataSourceUUID
                && stored.notion?.titleProperty == "Task name" && stored.notion?.kind == .database)

        let hiddenToken = NDNotionStub.token { _ in NDNotion.error(404, "object_not_found") }
        do {
            _ = try await NotionAPI.resolve(ND.pageUUID, token: hiddenToken, session: session)
            Issue.record("a page and database Notion doesn't show resolved")
        } catch {
            #expect(ND.english(error) == "The Notion page isn't shared with your integration: ··· → Connections", "\(error)")
        }
        #expect(NDRoutes.shared.requests(hiddenToken).map(\.path) == ["/v1/pages/\(ND.pageUUID)", "/v1/databases/\(ND.pageUUID)"])
    }

    @Test func s10_errorsMapAsInTheTable() async throws {
        func text(_ status: Int, _ code: String) -> String {
            NotionAPI.error(status: status, body: Data(#"{"object":"error","status":\#(status),"code":"\#(code)","message":"x"}"#.utf8))
                .message(language: "en")
        }
        #expect(text(401, "unauthorized") == "The Notion token isn't valid: paste a new one in Settings → Notes")
        #expect(text(403, "restricted_resource") == "The Notion page isn't shared with your integration: ··· → Connections")
        #expect(text(404, "object_not_found") == "The Notion page isn't shared with your integration: ··· → Connections")
        #expect(text(429, "rate_limited") == "Notion is busy: try again in a moment")
        #expect(text(400, "validation_error") == "Notion refused the note (validation_error)")
        #expect(text(503, "service_unavailable") == "Notion is having trouble (HTTP 503)")
        #expect(text(500, "internal_server_error") == "Notion is having trouble (HTTP 500)")

        let target = try ND.pageSettings().notion
        let session = NDNotionStub.session()
        let answers: [(NDReply, String)] = [
            (NDNotion.error(401, "unauthorized"), "The Notion token isn't valid: paste a new one in Settings → Notes"),
            (NDNotion.error(403, "restricted_resource"), "The Notion page isn't shared with your integration: ··· → Connections"),
            (NDNotion.error(404, "object_not_found"), "The Notion page isn't shared with your integration: ··· → Connections"),
            (NDNotion.error(429, "rate_limited"), "Notion is busy: try again in a moment"),
            (NDNotion.error(400, "validation_error"), "Notion refused the note (validation_error)"),
            (NDNotion.error(503, "service_unavailable"), "Notion is having trouble (HTTP 503)"),
            (.fail(.notConnectedToInternet), "Offline: not saved to Notion"),
            (.fail(.networkConnectionLost), "Offline: not saved to Notion"),
            (.fail(.cannotFindHost), "Offline: not saved to Notion"),
            (.fail(.timedOut), "Notion didn't answer within 15 s"),
        ]
        for (reply, expected) in answers {
            let token = NDNotionStub.token { _ in reply }
            do {
                _ = try await NotionDestination(target: target, token: token, session: session).save(ND.draft("Groceries\nmilk"))
                Issue.record("saved despite \(reply)")
            } catch {
                #expect(ND.english(error) == expected, "\(reply): \(error)")
            }
            let sent = NDRoutes.shared.requests(token)
            #expect(sent.count == 1, "\(reply): \(sent.count) requests")
            #expect(sent.first?.timeout == 15)
        }

        let unused = NDNotionStub.token { _ in NDNotion.created }
        for destination in [NotionDestination(target: target, token: nil, session: session),
                            NotionDestination(target: Config.default.notes.notion, token: unused, session: session)] {
            do {
                _ = try await destination.save(ND.draft("Groceries\nmilk"))
                Issue.record("saved without a token or a target")
            } catch {
                #expect(ND.english(error) == "Notion isn't set up: Settings → Notes", "\(error)")
            }
        }
        #expect(NDRoutes.shared.requests(unused).isEmpty)
        #expect(NDRoutes.shared.requests("(none)").isEmpty)
    }

    @Test func s11_secureInputRefusesNotionNotFolder() async throws {
        #expect(Composer.Messages.english.secureInputNote == "Secure input is on: not saved to Notion")

        let notion = ND.noteComposer("hello")
        notion.noteLeavesDevice = true
        notion.secureInputActive = { true }
        let refused = notion.handleKeyDown(enterKey).effects
        #expect(ND.saves(refused).isEmpty, "\(refused)")
        #expect(ND.notices(refused).contains(Composer.Messages.english.secureInputNote), "\(refused)")
        #expect(commits(refused).isEmpty)

        let open = ND.noteComposer("hello")
        open.noteLeavesDevice = true
        #expect(ND.saves(open.handleKeyDown(enterKey).effects) == ["hello"])

        let local = ND.noteComposer("hello")
        local.noteLeavesDevice = false
        local.secureInputActive = { true }
        #expect(ND.saves(local.handleKeyDown(enterKey).effects) == ["hello"])

        let folder = try ND.tempFolder()
        let folderDestination = MarkdownFolderDestination(folder: folder)
        #expect(!folderDestination.leavesDevice)
        _ = try await folderDestination.save(ND.draft("hello"))
        #expect(ND.files(folder) == ["hello.md"])
        #expect(NotionDestination(target: try ND.pageSettings().notion, token: "t", session: NDNotionStub.session()).leavesDevice)
        #expect(!NoteDestinations.make(Config.default.notes, system: NDFakeSystemNotes()).leavesDevice)
    }

    @Test func s12_reconcileLeavesFilesAndNotionPagesAlone() {
        let start = Date(timeIntervalSince1970: 1_790_000_000)
        let notesID = "x-coredata://ABCD-1234/ICNote/p42"
        let gone = "x-coredata://ABCD-1234/ICNote/p43"
        let kept = URL(fileURLWithPath: "/Users/someone/Vault/Inbox/kept.md").absoluteString
        let missing = URL(fileURLWithPath: "/Users/someone/Vault/Inbox/missing.md").absoluteString
        let page = "https://www.notion.so/Groceries-99998888777766665555444433332222"
        var notes = SavedNotes()
        notes.add(id: gone, title: "Gone from Notes", at: start)
        notes.add(id: page, title: "Groceries", at: start.addingTimeInterval(1))
        notes.add(id: missing, title: "Missing", at: start.addingTimeInterval(2))
        notes.add(id: kept, title: "Kept", at: start.addingTimeInterval(3))
        notes.add(id: notesID, title: "Old title", at: start.addingTimeInterval(4))

        notes.reconcile(with: [(id: notesID, title: "New title", modified: start.addingTimeInterval(5))], limit: SavedNotes.limit)
        #expect(notes.notes.map(\.id) == [notesID, kept, missing, page], "\(notes.notes.map(\.id))")
        #expect(notes.notes.first?.title == "New title")
        #expect(notes.notes.first { $0.id == kept }?.title == "Kept")
        var empty = notes
        empty.reconcile(with: [], limit: SavedNotes.limit)
        #expect(empty.notes.map(\.id) == [kept, missing, page])

        notes.dropMissingFiles(exists: { "\($0)".contains("kept.md") })
        #expect(notes.notes.map(\.id) == [notesID, kept, page], "\(notes.notes.map(\.id))")
        notes.dropMissingFiles(exists: { _ in true })
        #expect(notes.notes.map(\.id) == [notesID, kept, page])
    }

    @Test func s13_notesNeverSyncedAndAssistantCantChangeIt() throws {
        #expect(ICloudSync.neverSynced.contains("notes"))
        #expect(ICloudSync.category(of: "notes") == nil)
        #expect(Config.allKeys.contains("notes"))
        for key in ["notes", "notes.destination", "notes.folder", "notes.notion", "notes.notion.id"] {
            guard case .forbidden(_, false)? = AIConfig.Key.parse(key) else {
                Issue.record("\(key): \(String(describing: AIConfig.Key.parse(key)))")
                continue
            }
        }
        let preview = try AIC.preview([("notes.destination", "folder"), ("candidateLayout", "vertical")]).get()
        #expect(preview.rows.first { $0.key == "notes.destination" }?.isRefused == true)
        #expect(preview.edits == [.candidateLayout(.vertical)], "\(preview.edits)")
    }

    @Test func s14_failedSaveComesBackForEveryDestination() async throws {
        let text = "Groceries\nmilk\n\neggs"
        let parent = try ND.tempFolder("Vault")
        var folderSettings = Config.default.notes
        folderSettings.destination = .folder
        folderSettings.folder = parent.appendingPathComponent("Moved away").path
        let token = NDNotionStub.token { _ in .fail(.notConnectedToInternet) }
        let page = try ND.pageSettings().notion
        let destinations: [any NoteDestination] = [
            NoteDestinations.make(Config.default.notes, system: NDFakeSystemNotes(fails: true)),
            NoteDestinations.make(folderSettings, system: NDFakeSystemNotes()),
            NotionDestination(target: page, token: token, session: NDNotionStub.session()),
        ]
        for destination in destinations {
            let c = ND.noteComposer("x")
            let sent = c.handleKeyDown(enterKey).effects
            #expect(ND.saves(sent) == ["x"])
            #expect(c.draft.isEmpty)
            var failed = false
            do { _ = try await destination.save(ND.draft(text)) } catch { failed = true }
            #expect(failed, "\(destination.name) saved")
            #expect(c.restoreDraft(.note, text: text) == [.updateMarkedText, .showPanel], "\(destination.name)")
            #expect(c.draft == "@note " + text)
            let busy = ND.noteComposer("other")
            #expect(busy.restoreDraft(.note, text: text) == nil && busy.draft == "@note other")
        }
        #expect(ND.files(parent).isEmpty)
        #expect(NDRoutes.shared.requests(token).count == 1)
    }
}

import Foundation

public struct SavedNotes: Codable, Equatable, Sendable {
    public struct Note: Codable, Equatable, Sendable, Identifiable {
        public var id: String
        public var title: String
        public var saved: Date

        public init(id: String, title: String, saved: Date) {
            self.id = id
            self.title = NotesFormat.title(of: title, limit: SavedNotes.titleLength)
            self.saved = saved
        }
    }

    public static let limit = 30
    public static let titleLength = 80

    public private(set) var notes: [Note]

    public init(_ notes: [Note] = []) {
        self.notes = Array(notes.prefix(Self.limit))
    }

    public init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        self.init(try container.decode([Note].self, forKey: .notes))
    }

    public mutating func add(id: String, title: String, at date: Date) {
        notes.removeAll { $0.id == id }
        notes.insert(Note(id: id, title: title, saved: date), at: 0)
        if notes.count > Self.limit { notes.removeLast(notes.count - Self.limit) }
    }

    public func newest(_ count: Int) -> [Note] { Array(notes.prefix(max(count, 0))) }

    @discardableResult
    public mutating func reconcile(with listed: [(id: String, title: String, modified: Date)]?, limit: Int) -> Bool {
        guard let listed else { return false }
        var titles: [String: String] = [:]
        for note in listed where titles[note.id] == nil { titles[note.id] = NotesFormat.title(of: note.title, limit: Self.titleLength) }
        let wholeFolder = listed.count < limit
        let oldest = listed.map(\.modified).min()
        let before = notes
        notes = notes.compactMap { note in
            guard Self.isInNotes(note.id) else { return note }
            if let title = titles[note.id] {
                var note = note
                if !title.isEmpty { note.title = title }
                return note
            }
            let wouldBeListed = wholeFolder || oldest.map { note.saved.addingTimeInterval(-60) > $0 } == true
            return wouldBeListed ? nil : note
        }
        return notes != before
    }

    public mutating func remove(id: String) { notes.removeAll { $0.id == id } }

    public static func isInNotes(_ id: String) -> Bool { id.lowercased().hasPrefix("x-coredata:") }

    public var files: [URL] {
        notes.compactMap { note in URL(string: note.id).flatMap { $0.isFileURL ? $0 : nil } }
    }

    @discardableResult
    public mutating func dropMissingFiles(exists: (URL) -> Bool) -> Bool {
        let before = notes.count
        notes.removeAll { note in URL(string: note.id).map { $0.isFileURL && !exists($0) } ?? false }
        return notes.count != before
    }
}

public struct DismissedRows: Codable, Equatable, Sendable {
    public static let limit = 200
    public private(set) var ids: [String]

    public init(_ ids: [String] = []) { self.ids = Array(ids.suffix(Self.limit)) }

    public init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        self.init(try container.decode([String].self, forKey: .ids))
    }

    public func contains(_ id: String) -> Bool { ids.contains(id) }

    public mutating func dismiss(_ id: String) {
        ids.removeAll { $0 == id }
        ids.append(id)
        if ids.count > Self.limit { ids.removeFirst(ids.count - Self.limit) }
    }
}

public enum RowSwipe {
    public static let buttonWidth: CGFloat = 64
    public static let fullSwipe: CGFloat = 170

    public enum Rest: Equatable, Sendable {
        case closed, open, dismissed
    }

    public static func rest(offset: CGFloat, velocity: CGFloat = 0) -> Rest {
        if offset <= -fullSwipe { return .dismissed }
        if velocity > 300 { return .closed }
        if velocity < -300 || offset <= -buttonWidth / 2 { return .open }
        return .closed
    }

    public static func clamp(_ offset: CGFloat) -> CGFloat {
        guard offset < -fullSwipe else { return min(0, offset) }
        return -fullSwipe + (offset + fullSwipe) / 3
    }
}

public enum DashboardText {
    public static func counts(reminders: Int, moreReminders: Bool = false, running: Int, waiting: Int = 0,
                              language: String) -> String {
        let t = InterfaceWords(language: language)
        var parts: [String] = []
        let shown = "\(reminders)" + (moreReminders ? "+" : "")
        if reminders > 0 {
            parts.append(reminders == 1 && !moreReminders ? t.tr("1 个提醒", "1 reminder") : t.tr("\(shown) 个提醒", "\(shown) reminders"))
        }
        if running > 0 {
            parts.append(running == 1 ? t.tr("1 个任务进行中", "1 task running") : t.tr("\(running) 个任务进行中", "\(running) tasks running"))
        }
        if waiting > 0 { parts.append(t.tr("\(waiting) 个等你", "\(waiting) waiting for you")) }
        return parts.joined(separator: " · ")
    }

    public static func counts(reminders: Int, moreReminders: Bool = false, running: Int, waiting: Int = 0, chinese: Bool) -> String {
        counts(reminders: reminders, moreReminders: moreReminders, running: running, waiting: waiting,
               language: InterfaceLanguage.code(chinese: chinese))
    }

    public static func firstLine(_ text: String?) -> String? {
        guard let text else { return nil }
        for line in text.split(whereSeparator: \.isNewline) {
            let plain = line.replacingOccurrences(of: #"^\s*((#{1,6}|[-*+>]|\d+\.)\s+)+"#, with: "", options: .regularExpression)
                .replacingOccurrences(of: "**", with: "").replacingOccurrences(of: "`", with: "")
                .trimmingCharacters(in: .whitespaces)
            if !plain.isEmpty { return plain }
        }
        return nil
    }
}

public enum PanelPlacement {
    public static func topRight(_ size: CGSize, in visible: CGRect, margin: CGFloat = 12) -> CGRect {
        CGRect(x: visible.maxX - size.width - margin, y: visible.maxY - size.height - margin,
               width: size.width, height: size.height)
    }

    public static func below(_ anchor: CGRect, size: CGSize, visible screens: [CGRect], gap: CGFloat = 4) -> CGRect {
        let frame = CGRect(x: anchor.maxX - size.width, y: anchor.minY - gap - size.height, width: size.width, height: size.height)
        return onScreen(frame, visible: screens)
    }

    public static func onScreen(_ frame: CGRect, visible screens: [CGRect], margin: CGFloat = 12) -> CGRect {
        guard let first = screens.first else { return frame }
        if screens.contains(where: { $0.contains(frame) }) { return frame }
        let overlaps = screens.map { screen -> CGFloat in
            let common = screen.intersection(frame)
            return common.isNull ? 0 : common.width * common.height
        }
        guard let best = overlaps.indices.max(by: { overlaps[$0] < overlaps[$1] }), overlaps[best] > 0 else {
            return topRight(frame.size, in: first, margin: margin)
        }
        let screen = screens[best]
        var moved = frame
        moved.origin.x = frame.width > screen.width ? screen.minX : min(max(frame.minX, screen.minX), screen.maxX - frame.width)
        moved.origin.y = frame.height > screen.height ? screen.maxY - frame.height
                                                      : min(max(frame.minY, screen.minY), screen.maxY - frame.height)
        return moved
    }
}

public struct AgentTaskRow: Equatable, Sendable, Identifiable {
    public var id: String
    public var title: String
    public var progress: AgentSession.Progress
    public var isCutShort: Bool
    public var started: Date?
    public var reply: String?
    public var returns: AgentTaskReturn?
    public var askedIn: String?

    public init(id: String, title: String, progress: AgentSession.Progress, isCutShort: Bool = false, started: Date?, reply: String?,
                returns: AgentTaskReturn? = nil) {
        self.id = id
        self.title = title
        self.progress = progress
        self.isCutShort = isCutShort
        self.started = started
        self.reply = reply
        self.returns = returns
    }
}

public enum AgentTaskList {
    public static let limit = 30
    public static let shown = 5

    public static func matching(_ rows: [AgentTaskRow], _ query: String) -> [AgentTaskRow] {
        let words = query.lowercased().split(whereSeparator: \.isWhitespace)
        guard !words.isEmpty else { return rows }
        return rows.filter { row in
            let text = (row.title + " " + (row.reply ?? "")).lowercased()
            return words.allSatisfy { text.contains($0) }
        }
    }

    public static func started(_ session: AgentSession) -> Date? {
        guard let value = session.startedAt, value > 0 else { return nil }
        return Date(timeIntervalSince1970: value > 100_000_000_000 ? value / 1000 : value)
    }

    public static func newest(_ sessions: [AgentSession], limit: Int = limit) -> [AgentSession] {
        let time = { (session: AgentSession) in started(session)?.timeIntervalSince1970 ?? 0 }
        return Array(sessions.sorted { time($0) > time($1) }.prefix(max(limit, 0)))
    }

    public static func rows(_ sessions: [AgentSession], replies: [String: String],
                            prompt: (String) -> String? = { _ in nil },
                            returns: (String) -> AgentTaskReturn? = { _ in nil },
                            askedIn: (String) -> String? = { _ in nil }) -> [AgentTaskRow] {
        returningFirst(newest(sessions), \.progress) { returns($0.shortID) }.map { session in
            let title = [session.name, prompt(session.shortID)].lazy.compactMap { $0.map(oneLine) }.first { !$0.isEmpty }
            var row = AgentTaskRow(id: session.shortID, title: title ?? session.shortID, progress: session.progress, isCutShort: session.isCutShort,
                                   started: started(session), reply: replies[session.sessionId], returns: returns(session.shortID))
            row.askedIn = askedIn(session.shortID)
            return row
        }
    }

    static func oneLine(_ text: String) -> String {
        text.split(whereSeparator: { $0.isWhitespace || $0.isNewline }).joined(separator: " ")
    }
}

public struct AgentReplyCache: Equatable, Sendable {
    public struct Read: Equatable, Sendable {
        public var file: URL
        public var size: UInt64
        public var modified: Date
        public var reply: String?

        public init(file: URL, size: UInt64, modified: Date, reply: String?) {
            self.file = file
            self.size = size
            self.modified = modified
            self.reply = reply
        }
    }

    public static let tailBytes = 256 * 1024

    private var entries: [String: Read] = [:]

    public init() {}

    public var known: [String: Read] { entries }

    public mutating func store(_ read: [String: Read]) {
        entries.merge(read) { $1 }
    }

    public mutating func keep(only sessions: [AgentSession]) {
        let ids = Set(sessions.map(\.sessionId))
        entries = entries.filter { ids.contains($0.key) }
    }

    public var replies: [String: String] { entries.compactMapValues(\.reply) }

    public static func readChanged(_ sessions: [AgentSession], known: [String: Read], root: URL = ClaudeAgents.projectsRoot,
                                   tailBytes: Int = AgentReplyCache.tailBytes) -> [String: Read] {
        let fm = FileManager.default
        var read: [String: Read] = [:]
        for session in sessions {
            let before = known[session.sessionId]
            let file = before.map(\.file).flatMap { fm.fileExists(atPath: $0.path) ? $0 : nil }
                ?? ClaudeAgents.transcript(sessionId: session.sessionId, cwd: session.cwd, root: root)
            guard let file, let attributes = try? fm.attributesOfItem(atPath: file.path),
                  let size = (attributes[.size] as? NSNumber)?.uint64Value,
                  let modified = attributes[.modificationDate] as? Date else { continue }
            if let before, before.file == file, before.size == size, before.modified == modified { continue }
            let reply = DashboardText.firstLine(lastReply(tailOf: file, bytes: tailBytes))
            read[session.sessionId] = Read(file: file, size: size, modified: modified, reply: reply ?? before?.reply)
        }
        return read
    }

    static func lastReply(tailOf file: URL, bytes: Int) -> String? {
        tail(of: file, bytes: bytes).flatMap(ClaudeAgents.lastReply(in:))
    }

    static func tail(of file: URL, bytes: Int) -> String? {
        guard let handle = try? FileHandle(forReadingFrom: file) else { return nil }
        defer { try? handle.close() }
        guard let end = try? handle.seekToEnd() else { return nil }
        let start = end - min(end, UInt64(max(bytes, 0)))
        guard (try? handle.seek(toOffset: start)) != nil, var tail = try? handle.readToEnd() else { return nil }
        if start > 0 {
            guard let newline = tail.firstIndex(of: UInt8(ascii: "\n")) else { return nil }
            tail = tail[tail.index(after: newline)...]
        }
        return String(decoding: tail, as: UTF8.self)
    }
}

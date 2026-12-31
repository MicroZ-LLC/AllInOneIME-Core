import Foundation

public struct QuestionHistory: Codable, Equatable, Sendable {
    public struct Entry: Codable, Equatable, Sendable {
        public var question: String
        public var answer: String
        public var date: Date
        public var rounds: [QuestionChat.Round]?

        public init(question: String, answer: String, date: Date) {
            self.question = question
            self.answer = answer
            self.date = date
        }

        public init(rounds: [QuestionChat.Round], date: Date) {
            let rounds = rounds.count > Self.keptRounds + 1 ? [rounds[0]] + rounds.suffix(Self.keptRounds) : rounds
            let last = rounds.last
            self.init(
                question: rounds.first?.question ?? "", answer: last.map { $0.answer.isEmpty ? $0.versions.first ?? "" : $0.answer } ?? "",
                date: date)
            self.rounds = rounds.count > 1 || rounds.contains { !$0.versions.isEmpty } ? rounds : nil
        }

        public static let keptRounds = 20

        public var thread: [QuestionChat.Round] {
            if let rounds, !rounds.isEmpty { return rounds }
            return [QuestionChat.Round(question: question, answer: answer)]
        }
    }

    public private(set) var entries: [Entry] = []

    public static let limit = 5

    public init(entries: [Entry] = []) {
        var seen = Set<String>()
        self.entries = Array(entries.filter { seen.insert(Self.key($0.question)).inserted }.prefix(Self.limit))
    }

    public mutating func record(_ entry: Entry) {
        let question = entry.question.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !question.isEmpty, !entry.answer.isEmpty else { return }
        var entry = entry
        entry.question = question
        if entry.rounds?.isEmpty == false { entry.rounds![0].question = question }
        let key = Self.key(question)
        entries = Array(([entry] + entries.filter { Self.key($0.question) != key }).prefix(Self.limit))
    }

    static func key(_ question: String) -> String {
        question.split(whereSeparator: \.isWhitespace).joined(separator: " ").lowercased()
    }

    public func matching(_ query: String) -> [Entry] {
        entries.filter { Self.matches($0.question, query) }
    }

    public static func matches(_ question: String, _ query: String) -> Bool {
        let words = query.split(whereSeparator: \.isWhitespace)
        guard !words.isEmpty else { return true }
        let options: String.CompareOptions = [.caseInsensitive, .diacriticInsensitive, .widthInsensitive]
        let unspaced = question.filter { !$0.isWhitespace }
        return words.allSatisfy { question.range(of: $0, options: options) != nil || unspaced.range(of: $0, options: options) != nil }
    }

    public static var defaultURL: URL {
        CorePaths.dataDir.appendingPathComponent("recent-questions.json")
    }

    public static func load(from url: URL = defaultURL) -> QuestionHistory {
        guard let data = try? Data(contentsOf: url), let history = try? decoder.decode(QuestionHistory.self, from: data) else {
            return QuestionHistory()
        }
        return QuestionHistory(entries: history.entries)
    }

    public struct UnreadableFile: Error, Sendable {}

    @discardableResult
    public func write(to url: URL = defaultURL) throws -> String? {
        try Self.fileLock.withLock { try writeHeld(to: url) }
    }

    func writeHeld(to url: URL, queued: Int? = nil) throws -> String? {
        let files = FileManager.default
        guard !entries.isEmpty else {
            do {
                try files.removeItem(at: url)
            } catch {
                if !StoreFile.isNoSuchFile(error) { throw error }
            }
            QuestionsSwitchOff.written(url, questions: false, queued: queued)
            return nil
        }
        let found = StoreFile.read(url)
        guard found.writable else { throw UnreadableFile() }
        let folder = url.deletingLastPathComponent()
        try files.createDirectory(at: folder, withIntermediateDirectories: true)
        let aside = try Self.setAsideIfUnreadable(url, found: found)
        try Self.replace(url, with: Self.encoder.encode(self))
        QuestionsSwitchOff.written(url, questions: true, queued: queued)
        return aside
    }

    static let fileLock = NSLock()
    static let fileQueue = DispatchQueue(label: "com.allinoneime.recent-questions", qos: .utility)

    @discardableResult
    public static func update(at url: URL = defaultURL, _ change: (inout QuestionHistory) -> Void) throws
        -> (history: QuestionHistory, setAside: String?)
    {
        try update(at: url, queued: nil, change)
    }

    static func update(at url: URL, queued: Int?, _ change: (inout QuestionHistory) -> Void) throws
        -> (history: QuestionHistory, setAside: String?)
    {
        try fileLock.withLock {
            defer { if let queued { QuestionsSwitchOff.ran(queued) } }
            var history = QuestionHistory()
            switch StoreFile.read(url) {
            case .unreadable: throw UnreadableFile()
            case let .value(data):
                if let read = try? decoder.decode(QuestionHistory.self, from: data) { history = QuestionHistory(entries: read.entries) }
            case .missing, .undecodable: break
            }
            if let queued, QuestionsSwitchOff.forgotten(queued, at: url) { return (history, nil) }
            change(&history)
            let aside = try history.writeHeld(to: url, queued: queued)
            return (history, aside)
        }
    }

    static let afterTicket = Locked<@Sendable (URL) -> Void>(initialState: { _ in })

    public static func updateLater(
        at url: URL = defaultURL, _ change: @escaping @Sendable (inout QuestionHistory) -> Void,
        done: @escaping @Sendable (Result<(history: QuestionHistory, setAside: String?), Error>) -> Void = { _ in }
    ) {
        let queued = QuestionsSwitchOff.queue(url)
        afterTicket.withLock { $0 }(url)
        fileQueue.async { done(Result { try update(at: url, queued: queued, change) }) }
    }

    public static func clearLater(at url: URL = defaultURL, done: @escaping @Sendable (Result<Void, Error>) -> Void = { _ in }) {
        let queued = QuestionsSwitchOff.queue(url)
        fileQueue.async {
            done(
                Result {
                    try fileLock.withLock {
                        defer { QuestionsSwitchOff.ran(queued) }
                        _ = try QuestionHistory().writeHeld(to: url, queued: queued)
                    }
                })
        }
    }

    static func deletionsURL(of url: URL) -> URL {
        url.deletingLastPathComponent().appendingPathComponent(url.deletingPathExtension().lastPathComponent + "-deleted")
    }

    static func setAsideIfUnreadable(_ url: URL, found: StoreFile.Found<Data>) throws -> String? {
        let files = FileManager.default
        guard let data = found.value, (try? decoder.decode(QuestionHistory.self, from: data)) == nil else { return nil }
        try Data(ICloudSync.dateText(Platform.current.clock.now).utf8).write(to: setAsideMark(of: url), options: .atomic)
        do {
            return try ICloudSyncFolder(url: url.deletingLastPathComponent()).setAside(url.lastPathComponent)
        } catch {
            if files.fileExists(atPath: url.path) { throw error }
            return nil
        }
    }

    public static func setAsideMark(of url: URL) -> URL {
        url.deletingLastPathComponent().appendingPathComponent(url.deletingPathExtension().lastPathComponent + "-set-aside")
    }

    static func replace(_ url: URL, with data: Data) throws {
        try Platform.current.files.writePrivate(data, to: url)
    }

    private static var encoder: JSONEncoder {
        let encoder = JSONEncoder()
        encoder.dateEncodingStrategy = .iso8601
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        return encoder
    }

    private static var decoder: JSONDecoder {
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        return decoder
    }
}

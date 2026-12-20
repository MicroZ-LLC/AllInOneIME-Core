import Foundation

public struct OpenHistory: Codable, Equatable, Sendable {
    public struct Entry: Codable, Equatable, Sendable {
        public var path: String
        public var date: Date

        public init(path: String, date: Date) {
            self.path = path
            self.date = date
        }
    }

    public static let limit = 200
    public private(set) var entries: [Entry] = []

    public init(entries: [Entry] = []) {
        self.entries = entries
    }

    public mutating func record(_ path: String, at date: Date = Platform.current.clock.now) {
        entries.removeAll { $0.path == path }
        entries.insert(Entry(path: path, date: date), at: 0)
        if entries.count > Self.limit { entries.removeLast(entries.count - Self.limit) }
    }

    var lastOpened: [String: Date] {
        Dictionary(entries.map { ($0.path, $0.date) }, uniquingKeysWith: { max($0, $1) })
    }
}

public enum FileSearchRanking {
    public struct Found: Equatable, Sendable {
        public var path: String
        public var lastUsed: Date?
        public var modified: Date?
        public var names: [String]
        public var isPlace: Bool

        public init(path: String, lastUsed: Date? = nil, modified: Date? = nil, names: [String] = [], isPlace: Bool = false) {
            self.path = path
            self.lastUsed = lastUsed
            self.modified = modified
            self.names = names
            self.isPlace = isPlace
        }

        public var latest: Date? { lastUsed.map { used in modified.map { max(used, $0) } ?? used } ?? modified }

        var ranksAsApp: Bool { isPlace || FileSearchRanking.isApp(path) }
    }

    public static let maxNameSearches = 3
    public static let maxNamesForContent = 2

    public static func keywords(in query: String) -> [String] {
        query.split(whereSeparator: \.isWhitespace).map(String.init)
    }

    public static func nameSearches(_ keywords: [String]) -> [String] {
        var seen = Set<String>()
        var distinct = keywords.filter { !$0.hasPrefix("-") && seen.insert(folded($0)).inserted }
        if distinct.contains(where: { !isSingleASCII($0) }) { distinct.removeAll(where: isSingleASCII) }
        let longestFirst = distinct.enumerated().sorted {
            $0.element.count != $1.element.count ? $0.element.count > $1.element.count : $0.offset < $1.offset
        }
        return longestFirst.prefix(maxNameSearches).map(\.element)
    }

    public static func searchesAsYouType(_ query: String) -> Bool {
        query.hasPrefix("/") || query.hasPrefix("~") || keywords(in: query).contains { !isSingleASCII($0) }
    }

    public static func contentPredicate(_ keywords: [String]) -> String? {
        guard keywords.joined().count >= 2 else { return nil }
        return keywords.map { "kMDItemTextContent == \"\(escaped($0))\"cdw" }.joined(separator: " && ")
    }

    public static func escaped(_ keyword: String) -> String {
        var escaped = ""
        for character in keyword {
            if character == "\\" || character == "\"" || character == "*" || character == "?" { escaped.append("\\") }
            escaped.append(character)
        }
        return escaped
    }

    public static func matches(_ path: String, names: [String] = [], keywords: [String], places: [Found] = []) -> Bool {
        let name = name(of: path)
        return keywords.allSatisfy { keyword in
            contains(path, keyword) || names.contains { contains($0, keyword) } || isInside(path, placeNamed: keyword, places)
        } && keywords.contains { keyword in contains(name, keyword) || names.contains { contains($0, keyword) } }
    }

    static func isInside(_ path: String, placeNamed keyword: String, _ places: [Found]) -> Bool {
        guard !places.isEmpty else { return false }
        let keyword = folded(keyword)
        return places.contains { place in
            path.hasPrefix(place.path.hasSuffix("/") ? place.path : place.path + "/") && place.names.contains { folded($0) == keyword }
        }
    }

    public static func scopingPlaces(_ apps: [Found]) -> [Found] {
        let places = apps.filter(\.isPlace)
        return places.filter { place in !places.contains { $0.path != place.path && $0.path.hasPrefix(place.path + "/") } }
    }

    static func name(of path: String) -> String {
        let name = (path as NSString).lastPathComponent
        return isApp(path) ? (name as NSString).deletingPathExtension : name
    }

    public static func isNoise(_ path: String) -> Bool {
        path.hasSuffix(".pyc") || path.split(separator: "/").dropLast().contains { folder in
            let folder = folder.lowercased()
            return folder.hasSuffix("_files") || noiseFolders.contains(folder)
        }
    }

    static let noiseFolders: Set<String> = ["__pycache__", "site-packages", "venv", ".venv", "build", "dist"]

    public static let attributes = ["-attr", "kMDItemLastUsedDate", "-attr", "kMDItemContentModificationDate"]
    static let lastUsedField = Array("   kMDItemLastUsedDate = ".utf8)
    static let modifiedField = Array("   kMDItemContentModificationDate = ".utf8)

    public static func parse(_ output: Data) -> [Found] {
        output.withUnsafeBytes { raw in
            let bytes = raw.bindMemory(to: UInt8.self)
            guard let base = bytes.baseAddress else { return [] }
            var found: [Found] = []
            var start = 0
            while start < bytes.count, let hit = memchr(base + start, Int32(UInt8(ascii: "\n")), bytes.count - start) {
                let newline = base.distance(to: hit.assumingMemoryBound(to: UInt8.self))
                var end = newline
                let modified = takeField(modifiedField, from: bytes, start: start, end: &end)
                let lastUsed = takeField(lastUsedField, from: bytes, start: start, end: &end)
                if end > start {
                    let path = String(decoding: UnsafeBufferPointer(rebasing: bytes[start..<end]), as: UTF8.self)
                    found.append(Found(path: path, lastUsed: lastUsed, modified: modified))
                }
                start = newline + 1
            }
            return found
        }
    }

    private static func takeField(_ name: [UInt8], from bytes: UnsafeBufferPointer<UInt8>, start: Int, end: inout Int) -> Date? {
        guard let base = bytes.baseAddress else { return nil }
        let latest = end - name.count - 1, earliest = max(start, end - name.count - 40)
        guard latest >= earliest else { return nil }
        for at in stride(from: latest, through: earliest, by: -1) where memcmp(base + at, name, name.count) == 0 {
            let value = UnsafeBufferPointer(rebasing: bytes[(at + name.count)..<end])
            end = at
            return date(value)
        }
        return nil
    }

    static func date(_ text: UnsafeBufferPointer<UInt8>) -> Date? {
        guard text.count == 25, text[4] == 45, text[7] == 45, text[10] == 32, text[13] == 58, text[16] == 58, text[19] == 32,
              text[20] == 43 || text[20] == 45 else { return nil }
        func number(_ from: Int, _ digits: Int) -> Int? {
            var value = 0
            for index in from..<(from + digits) {
                guard (48...57).contains(text[index]) else { return nil }
                value = value * 10 + Int(text[index] - 48)
            }
            return value
        }
        guard let year = number(0, 4), let month = number(5, 2), let day = number(8, 2), let hour = number(11, 2),
              let minute = number(14, 2), let second = number(17, 2), let offsetHours = number(21, 2),
              let offsetMinutes = number(23, 2), (1...12).contains(month), (1...31).contains(day) else { return nil }
        let offset = (offsetHours * 3600 + offsetMinutes * 60) * (text[20] == 45 ? -1 : 1)
        let seconds = daysSince1970(year: year, month: month, day: day) * 86400 + hour * 3600 + minute * 60 + second - offset
        return Date(timeIntervalSince1970: TimeInterval(seconds))
    }

    static func daysSince1970(year: Int, month: Int, day: Int) -> Int {
        let year = month <= 2 ? year - 1 : year
        let era = (year >= 0 ? year : year - 399) / 400
        let yearOfEra = year - era * 400
        let dayOfYear = (153 * (month > 2 ? month - 3 : month + 9) + 2) / 5 + day - 1
        let dayOfEra = yearOfEra * 365 + yearOfEra / 4 - yearOfEra / 100 + dayOfYear
        return era * 146_097 + dayOfEra - 719_468
    }

    typealias Key = (opened: Double, app: Int, date: Double, inName: Int, startsWith: Int, depth: Int, length: Int, index: Int)

    static func precedes(_ a: Key, _ b: Key) -> Bool {
        let first = (a.opened, a.app, a.date, a.inName, a.startsWith, a.depth)
        let second = (b.opened, b.app, b.date, b.inName, b.startsWith, b.depth)
        return first != second ? first < second : (a.length, a.index) < (b.length, b.index)
    }

    public static func rank(_ files: [Found], keywords: [String], history: OpenHistory, limit: Int = .max,
                            oneOfEachName: Bool = false) -> [Found] {
        let opened = history.lastOpened
        var seen = Set<String>()
        var keyed: [(file: Found, key: Key)] = []
        keyed.reserveCapacity(files.count)
        for (index, file) in files.enumerated() where seen.insert(file.path).inserted {
            keyed.append((file, key(file, index: index, keywords: keywords, opened: opened)))
        }
        if oneOfEachName {
            var first: [String: Int] = [:]
            for (position, item) in keyed.enumerated() {
                let name = folded((item.file.path as NSString).lastPathComponent)
                if let other = first[name], precedes(keyed[other].key, item.key) { continue }
                first[name] = position
            }
            keyed = first.values.sorted().map { keyed[$0] }
        }
        guard keyed.count > limit else { return keyed.sorted { precedes($0.key, $1.key) }.map(\.file) }
        guard limit > 0 else { return [] }
        var best: [(file: Found, key: Key)] = []
        best.reserveCapacity(limit + 1)
        for item in keyed {
            if best.count == limit, !precedes(item.key, best[limit - 1].key) { continue }
            var low = 0, high = best.count
            while low < high {
                let middle = (low + high) / 2
                if precedes(best[middle].key, item.key) { low = middle + 1 } else { high = middle }
            }
            best.insert(item, at: low)
            if best.count > limit { best.removeLast() }
        }
        return best.map(\.file)
    }

    static func key(_ file: Found, index: Int, keywords: [String], opened: [String: Date]) -> Key {
        let name = (file.path as NSString).lastPathComponent
        var inName = 0, startsWith = false
        func score(_ text: String) {
            inName = max(inName, keywords.reduce(0) { $0 + (contains(text, $1) ? 1 : 0) })
            startsWith = startsWith || keywords.contains { contains(text, $0, options: .anchored) }
        }
        score(name)
        file.names.forEach(score)
        return (opened: opened[file.path].map { -$0.timeIntervalSinceReferenceDate } ?? .infinity,
                app: file.ranksAsApp ? 0 : 1,
                date: file.latest.map { -$0.timeIntervalSinceReferenceDate } ?? .infinity,
                inName: -inName,
                startsWith: startsWith ? 0 : 1,
                depth: file.path.utf8.reduce(0) { $0 + ($1 == UInt8(ascii: "/") ? 1 : 0) },
                length: name.count,
                index: index)
    }

    public static func search(_ query: String, limit: Int, history: OpenHistory, apps: [Found] = [],
                              isCandidate: (String) -> Bool,
                              byName: ([String]) -> [Found],
                              byContent: (String) -> [Found],
                              namesFound: (([(path: String, matchedContent: Bool)]) -> Void)? = nil)
        -> [(path: String, matchedContent: Bool)] {
        let words = keywords(in: query)
        let searched = nameSearches(words)
        guard !searched.isEmpty else { return [] }
        let places = scopingPlaces(apps)
        var named = apps.filter { matches($0.path, names: $0.names, keywords: words, places: places) }
        var position = Dictionary(named.enumerated().map { ($1.path, $0) }, uniquingKeysWith: { first, _ in first })
        let indexed = Set(apps.map(\.path))
        for file in byName(searched) where isCandidate(file.path) && !isNoise(file.path) {
            if let at = position[file.path] {
                named[at].lastUsed = named[at].lastUsed ?? file.lastUsed
                named[at].modified = named[at].modified ?? file.modified
            } else if !indexed.contains(file.path),
                      words.count == 1 ? !onlyByExtension(file.path, words[0]) : matches(file.path, keywords: words, places: places) {
                position[file.path] = named.count
                named.append(file)
            }
        }
        var listed = rank(named, keywords: words, history: history, limit: limit).map { (path: $0.path, matchedContent: false) }
        guard named.count <= maxNamesForContent, !named.contains(where: \.ranksAsApp), listed.count < limit,
              SearchResult.web(query) == nil, let predicate = contentPredicate(words) else { return listed }
        namesFound?(listed)
        let contents = byContent(predicate).filter { isCandidate($0.path) && !isNoise($0.path) && position[$0.path] == nil }
        listed += rank(contents, keywords: words, history: history, limit: limit - listed.count, oneOfEachName: true)
            .map { (path: $0.path, matchedContent: true) }
        return listed
    }

    static func onlyByExtension(_ path: String, _ keyword: String) -> Bool {
        isApp(path) && contains((path as NSString).lastPathComponent, keyword) && !contains(name(of: path), keyword)
    }

    public static func placing(_ web: SearchResult, in files: [SearchResult], query: String, limit: Int) -> [SearchResult] {
        let typed = folded(query.trimmingCharacters(in: .whitespacesAndNewlines))
        func isNamedLikeIt(_ file: SearchResult) -> Bool {
            !file.isFolder && folded((file.path as NSString).lastPathComponent) == typed
        }
        let others = files.filter { $0.path != web.path }
        return Array((others.filter(isNamedLikeIt) + [web] + others.filter { !isNamedLikeIt($0) }).prefix(limit))
    }

    static func isApp(_ path: String) -> Bool { path.suffix(4).lowercased() == ".app" }

    static func isSingleASCII(_ keyword: String) -> Bool {
        keyword.count == 1 && keyword.unicodeScalars.allSatisfy(\.isASCII)
    }

    static func contains(_ text: String, _ keyword: String, options: String.CompareOptions = []) -> Bool {
        text.range(of: keyword, options: options.union([.caseInsensitive, .diacriticInsensitive])) != nil
    }

    static func folded(_ text: String) -> String {
        text.folding(options: [.caseInsensitive, .diacriticInsensitive], locale: nil)
    }
}

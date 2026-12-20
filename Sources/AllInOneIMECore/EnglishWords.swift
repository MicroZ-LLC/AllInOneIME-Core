import Foundation

public enum EnglishWords {
    public static func key(_ word: String) -> String {
        String(word.lowercased().filter { $0.isASCII && ($0.isLetter || $0.isNumber) })
    }

    public static let maxWords = 2000
    public static let maxLength = 40
    public static let minPrefix = 3
    public static let maxLearned = 24

    public static func word(_ text: String) -> String? {
        let trimmed = text.split(whereSeparator: \.isWhitespace).joined(separator: " ")
        guard (2...maxLength).contains(trimmed.count), let first = trimmed.first, first.isASCII, first.isLetter,
              trimmed.allSatisfy({ $0.isASCII && ($0.isLetter || $0.isNumber || " -.+&'_/".contains($0)) }),
              key(trimmed).filter(\.isLetter).count >= 2 else { return nil }
        return trimmed
    }

    public static func offered(_ config: Config, jargon: [JargonEntry]) -> [String] {
        let terms = jargon.map(\.term).filter { word($0) != nil && !looksSecret($0, hidden: []) }
        var seen = Set<String>()
        return (config.englishWords + terms + curated).compactMap(word).filter { seen.insert(key($0)).inserted }
    }

    public static func learnable(_ typed: String, known: Set<String>, dictionary: EnglishDictionary, hidden: [String],
                                 fuzzy: [String] = [], scheme: PinyinScheme = .full, removed: Set<String> = []) -> Bool {
        guard (3...maxLearned).contains(typed.count), typed.allSatisfy({ $0.isASCII && $0.isLetter }) else { return false }
        let k = key(typed)
        return !known.contains(k) && !dictionary.contains(k) && !removed.contains(k)
            && !Pinyin.isPinyin(k, fuzzy: fuzzy, scheme: scheme)
            && k.contains(where: { "aeiouy".contains($0) }) && !looksSecret(typed, hidden: hidden)
    }

    static let remoteApps = [
        "com.microsoft.rdc", "com.apple.screensharing", "com.edovia.screens", "com.p5sys.jump", "com.parallels.",
        "com.vmware.", "com.omnissa.horizon", "com.utmapp.", "org.virtualbox.app.", "com.citrix.", "com.philandro.anydesk",
        "com.teamviewer.", "com.realvnc.", "com.google.chromeremotedesktop", "tv.parsec.", "com.carriez.rustdesk",
        "com.splashtop.", "com.nomachine.", "com.amazon.workspaces",
        "com.termius", "com.lemonmojo.royaltsx", "io.coressh.", "com.vandyke.securecrt", "com.panic.prompt",
        "com.appliedphasor.secure-shellfish",
    ]

    static let remotePrograms: Set<String> = [
        "mstsc.exe", "msrdc.exe", "msrdcw.exe", "vmconnect.exe", "vmware.exe", "vmplayer.exe", "virtualboxvm.exe",
        "vmware-view.exe", "horizon-client.exe", "vmware-remotemks.exe", "wfica32.exe", "cdviewer.exe", "anydesk.exe",
        "teamviewer.exe", "rustdesk.exe", "parsecd.exe", "strwinclt.exe", "nxplayer.exe", "nxplayer.bin", "workspaces.exe",
        "vncviewer.exe", "tvnviewer.exe", "rdcman.exe", "royalts.exe", "mremoteng.exe", "remotedesktopmanager.exe",
        "remotedesktopmanager64.exe",
        "termius.exe", "securecrt.exe", "xshell.exe", "bvterm.exe", "finalshell.exe", "electerm.exe",
    ]
    static let remotePackages = ["microsoft.remotedesktop_", "microsoftcorporationii.windows365_"]

    public static func isRemote(_ app: String?) -> Bool {
        guard let app = app?.lowercased() else { return false }
        if app.hasPrefix("win:") {
            let id = String(app.dropFirst(4))
            return remotePrograms.contains(id) || remotePackages.contains { id.hasPrefix($0) }
        }
        return remoteApps.contains { app.hasPrefix($0) }
    }

    public static func learns(_ typed: String, in field: FieldInfo, secureInput: Bool, config: () -> Config, offered: [String],
                              dictionary: EnglishDictionary, removed: @autoclosure () -> Set<String> = [],
                              typedOnce: TypedOnce) -> Bool {
        learns(typed, in: field, secureInput: secureInput, config: config, known: Set(offered.map(key)),
               dictionary: dictionary, removed: removed(), typedOnce: typedOnce)
    }

    public static func learns(_ typed: String, in field: FieldInfo, secureInput: Bool, config: () -> Config,
                              known: @autoclosure () -> Set<String>, dictionary: EnglishDictionary,
                              removed: @autoclosure () -> Set<String> = [], typedOnce: TypedOnce) -> Bool {
        guard let config = learningConfig(in: field, secureInput: secureInput, config: config) else { return false }
        return !dictionary.contains(typed)
            && learnable(typed, known: known(), dictionary: dictionary, hidden: config.redaction.customWords,
                         fuzzy: config.fuzzyPinyin, scheme: config.typedPinyin, removed: removed())
            && typedOnce.again(typed)
    }

    static func mayLearn(in field: FieldInfo, secureInput: Bool, config: () -> Config) -> Bool {
        learningConfig(in: field, secureInput: secureInput, config: config) != nil
    }

    private static func learningConfig(in field: FieldInfo, secureInput: Bool, config: () -> Config) -> Config? {
        guard !secureInput, !field.secure, !field.terminal, !isRemote(field.app), !PasswordManagers.contains(field.app) else {
            return nil
        }
        let config = config()
        return config.learnsEnglishWords && config.allowsAI(in: field.app) ? config : nil
    }

    static func allows(_ typed: String, in app: String?, config: Config, known: Set<String>, dictionary: EnglishDictionary,
                       removed: Set<String>) -> Bool {
        config.learnsEnglishWords && config.allowsAI(in: app)
            && learnable(typed, known: known, dictionary: dictionary, hidden: config.redaction.customWords,
                         fuzzy: config.fuzzyPinyin, scheme: config.typedPinyin, removed: removed)
    }

    public static func learnsTypedInEnglish(_ typed: String, in field: FieldInfo, secureInput: Bool, config: () -> Config,
                                            offered: [String], dictionary: EnglishDictionary,
                                            removed: @autoclosure () -> Set<String> = [], typedOnce: TypedOnce) -> Bool {
        learnsTypedInEnglish(typed, in: field, secureInput: secureInput, config: config, known: Set(offered.map(key)),
                             dictionary: dictionary, removed: removed(), typedOnce: typedOnce)
    }

    public static func learnsTypedInEnglish(_ typed: String, in field: FieldInfo, secureInput: Bool, config: () -> Config,
                                            known: @autoclosure () -> Set<String>, dictionary: EnglishDictionary,
                                            removed: @autoclosure () -> Set<String> = [], typedOnce: TypedOnce) -> Bool {
        guard let first = typed.first, !first.isUppercase else { return false }
        return learns(typed, in: field, secureInput: secureInput, config: config, known: known(), dictionary: dictionary,
                      removed: removed(), typedOnce: typedOnce)
    }

    static func looksSecret(_ text: String, hidden: [String]) -> Bool {
        let letters = key(text)
        if hidden.contains(where: { let word = key($0); return !word.isEmpty && letters.contains(word) }) { return true }
        if !Redaction.find(text, settings: RedactionSettings(enabled: true, customWords: hidden)).isEmpty { return true }
        return Redaction.isKey(text) || looksRandom(text)
    }

    static func looksRandom(_ text: String) -> Bool {
        let k = key(text)
        let digits = k.filter(\.isNumber).count
        if digits >= 3, digits * 2 >= k.count { return true }
        var consonants = 0, repeated = 1
        var previous: Character?
        for c in k {
            consonants = c.isLetter && !"aeiouy".contains(c) ? consonants + 1 : 0
            repeated = c == previous ? repeated + 1 : 1
            previous = c
            if consonants >= 6 || repeated >= 3 { return true }
        }
        return false
    }

    public final class TypedOnce: @unchecked Sendable {
        public static let limit = 200
        private var keys: [String] = []

        public init() {}

        public func again(_ typed: String) -> Bool {
            let k = EnglishWords.key(typed)
            if let i = keys.firstIndex(of: k) {
                keys.remove(at: i)
                return true
            }
            keys.append(k, keepingLast: Self.limit)
            return false
        }
    }

    public final class Held: @unchecked Sendable {
        private var words: [(typed: String, app: String?)] = []

        public init() {}

        var isEmpty: Bool { words.isEmpty }

        func hold(_ typed: String, in app: String?) {
            words.append((typed, app), keepingLast: TypedOnce.limit)
        }

        func take() -> [(typed: String, app: String?)] {
            defer { words = [] }
            return words
        }
    }

    @discardableResult
    public static func learn(_ typed: String, at url: URL) throws -> Bool {
        try learn([typed], at: url)
    }

    @discardableResult
    public static func learn(_ words: [String], at url: URL) throws -> Bool {
        try write(words.map(Change.learn), at: url)
    }

    public enum Change: Equatable, Sendable {
        case learn(String)
        case remove(String)
    }

    @discardableResult
    public static func write(_ changes: [Change], at url: URL) throws -> Bool {
        AIConfig.fileLock.lock(); defer { AIConfig.fileLock.unlock() }
        guard FileManager.default.fileExists(atPath: url.path) else {
            var config = try Config.load(from: url)
            let lists = Lists(words: config.englishWords, added: config.addedEnglishWords, removed: config.removedCandidates)
            let new = lists.with(changes)
            guard new != lists else { return false }
            (config.englishWords, config.removedCandidates) = (new.words, new.removed)
            try config.write(to: url)
            return true
        }
        var changed = false
        try AIConfig.patchingFile(at: url) { file in
            let lists = Lists(words: file[Config.englishWordsKey]?.strings ?? [],
                              added: file[Config.addedEnglishWordsKey]?.strings ?? [],
                              removed: file[Config.removedCandidatesKey]?.strings ?? [])
            let new = lists.with(changes)
            for (key, old, list) in [(Config.englishWordsKey, lists.words, new.words),
                                     (Config.removedCandidatesKey, lists.removed, new.removed)] where list != old {
                file[key] = list.isEmpty ? nil : .array(list.map { .string($0) })
                changed = true
            }
        }
        return changed
    }

    private struct Lists: Equatable {
        var words: [String]
        let added: [String]
        var removed: [String]

        func with(_ changes: [Change]) -> Lists {
            var out = self
            for change in changes {
                switch change {
                case let .learn(typed):
                    if RemovedCandidates.keys(out.removed).contains(key(typed)) { continue }
                    out.words = learning(typed, into: out.words, added: out.added)
                case let .remove(text):
                    out.removed = RemovedCandidates.adding(text, to: out.removed)
                }
            }
            return out
        }
    }

    public final class Writer: @unchecked Sendable {
        private let written: @Sendable (URL) -> Void
        private let waiting = Locked<[(change: Change, url: URL)]>(initialState: [])
        private let unwritten = Locked<[(candidate: String, url: URL)]>(initialState: [])
        private var kept: [(change: Change, url: URL)] = []
        private let queue = DispatchQueue(label: "com.allinoneime.english-words", qos: .utility)

        public init(written: @escaping @Sendable (URL) -> Void = { _ in }) {
            self.written = written
        }

        public func learn(_ typed: String, at url: URL) {
            add(.learn(typed), at: url)
        }

        public func remove(_ candidate: String, at url: URL) {
            add(.remove(candidate), at: url)
        }

        public func unwrittenRemovals(at url: URL) -> [String] {
            unwritten.withLock { $0.filter { $0.url == url }.map(\.candidate) }
        }

        private func add(_ change: Change, at url: URL) {
            if case let .remove(candidate) = change { unwritten.withLock { $0.append((candidate, url)) } }
            let first = waiting.withLock { waiting -> Bool in
                defer { waiting.append((change, url)) }
                return waiting.isEmpty
            }
            if first { queue.async { self.write() } }
        }

        public func retry() {
            queue.async { if !self.kept.isEmpty { self.write() } }
        }

        public func flush() {
            queue.sync { write() }
        }

        @discardableResult
        public func drain(within seconds: TimeInterval) -> Bool {
            let done = Locked(initialState: false), finished = DispatchSemaphore(value: 0)
            queue.async {
                self.write()
                done.withLock { $0 = self.kept.isEmpty }
                finished.signal()
            }
            return finished.wait(timeout: .now() + seconds) == .success && done.withLock { $0 }
        }

        private func write() {
            let changes = kept + waiting.withLock { waiting -> [(change: Change, url: URL)] in
                defer { waiting = [] }
                return waiting
            }
            kept = []
            var start = changes.startIndex
            while start < changes.endIndex {
                let url = changes[start].url
                let end = changes[start...].firstIndex { $0.url != url } ?? changes.endIndex
                do {
                    if try EnglishWords.write(changes[start..<end].map(\.change), at: url) { written(url) }
                    settled(changes[start..<end])
                } catch {
                    kept += changes[start..<end]
                    EnglishWords.log.error("could not keep an English word or a removed candidate yet, kept to try again (\(String(describing: type(of: error))))")
                }
                start = end
            }
            let most = EnglishWords.maxWords + RemovedCandidates.maxCount
            if kept.count > most {
                settled(kept.prefix(kept.count - most))
                kept.removeFirst(kept.count - most)
            }
        }

        private func settled(_ changes: ArraySlice<(change: Change, url: URL)>) {
            unwritten.withLock { unwritten in
                for (change, url) in changes {
                    guard case let .remove(candidate) = change,
                          let at = unwritten.firstIndex(where: { $0.candidate == candidate && $0.url == url })
                    else { continue }
                    unwritten.remove(at: at)
                }
            }
        }
    }

    static let log = CoreLog(subsystem: "com.allinoneime.inputmethod.AllInOneIME", category: "ime")

    static func learning(_ typed: String, into list: [String], added: [String]) -> [String] {
        let new = newWords(typed, besides: list)
        return new.isEmpty ? list : capped(list + new, added: added)
    }

    public static func capped(_ list: [String], added: [String]) -> [String] {
        var excess = list.count - maxWords
        guard excess > 0 else { return list }
        let kept = Set(added.map(key))
        let out = list.filter { word in
            guard excess > 0, !kept.contains(key(word)) else { return true }
            excess -= 1
            return false
        }
        return Array(out.suffix(maxWords))
    }

    public static func withAdded(_ list: [String], added: [String]) -> [String] {
        var keys = Set(list.map(key))
        return capped(list + added.filter { keys.insert(key($0)).inserted }, added: added)
    }

    static func newWords(_ text: String, besides list: [String]) -> [String] {
        var keys = Set(list.map(key))
        return RedactionSettings.words(from: text).compactMap(word).filter { keys.insert(key($0)).inserted }
    }

    public struct Added: Equatable, Sendable {
        public var words: [String] = []
        public var refused: [String] = []

        public init(words: [String] = [], refused: [String] = []) {
            self.words = words
            self.refused = refused
        }
    }

    public static func isSensitive(_ word: String) -> Bool {
        !Redaction.find(word, settings: RedactionSettings(enabled: true)).isEmpty
    }

    @discardableResult
    public static func add(_ text: String, to config: inout Config) -> Added {
        let removed = RemovedCandidates.keys(config.removedCandidates)
        let found = newWords(text, besides: config.addedEnglishWords.filter { !removed.contains(key($0)) })
        let refused = found.filter(isSensitive)
        let new = found.filter { !isSensitive($0) }
        guard !new.isEmpty else { return Added(refused: refused) }
        let marked = Set(new.map(key))
        let added = config.addedEnglishWords.filter { !marked.contains(key($0)) } + new
        config.englishWords = capped(config.englishWords.filter { !marked.contains(key($0)) } + new, added: added)
        var keys = Set(config.englishWords.map(key))
        config.addedEnglishWords = added.filter { keys.remove(key($0)) != nil }
        config.removedCandidates = RemovedCandidates.restoring(words: new, from: config.removedCandidates)
        return Added(words: new, refused: refused)
    }

    public enum Refusal: Equatable, Sendable {
        case notAWord
        case sensitive
    }

    public static func edit(_ config: inout Config, to list: [String]) -> Refusal? {
        let had = Set(config.englishWords.map(key))
        let typed = list.filter { !had.contains(key($0)) }
        let words = typed.compactMap(word)
        if words.contains(where: isSensitive) { return .sensitive }
        if words.count < typed.count { return .notAWord }
        let kept = Set(list.map(key))
        for word in config.englishWords where !kept.contains(key(word)) { remove(word, from: &config) }
        if !words.isEmpty { add(words.joined(separator: ", "), to: &config) }
        return nil
    }

    public static func remove(_ word: String, from config: inout Config) {
        config.englishWords = removing(word, from: config.englishWords)
        config.addedEnglishWords = removing(word, from: config.addedEnglishWords)
    }

    public static func removing(_ word: String, from list: [String]) -> [String] {
        let k = key(word)
        return list.filter { key($0) != k }
    }
}

public struct EnglishDictionary: Sendable {
    private let keys: Set<String>

    public init(_ words: some Sequence<String>) {
        keys = Set(words.map(EnglishWords.key).filter { !$0.isEmpty })
    }

    public func contains(_ word: String) -> Bool { keys.contains(EnglishWords.key(word)) }
    public var count: Int { keys.count }

    static let file = "melt_eng.dict.yaml"

    public static func load(rimeData: URL) -> EnglishDictionary? {
        guard let data = try? Data(contentsOf: rimeData.appendingPathComponent(file)) else { return nil }
        var words: [String] = []
        for table in importedTables(String(decoding: data, as: UTF8.self)) {
            guard let table = try? Data(contentsOf: rimeData.appendingPathComponent(table + ".dict.yaml")) else { continue }
            words += entries(String(decoding: table, as: UTF8.self))
        }
        return words.isEmpty ? nil : EnglishDictionary(words)
    }

    static func importedTables(_ text: String) -> [String] {
        var tables: [String] = [], inList = false
        for line in text.split(omittingEmptySubsequences: false, whereSeparator: \.isNewline) {
            let trimmed = line.trimmingCharacters(in: .whitespaces)
            if trimmed == "..." { break }
            if trimmed.hasPrefix("import_tables:") {
                inList = true
            } else if inList, trimmed.hasPrefix("- ") {
                let name = trimmed.dropFirst(2).split(separator: "#", maxSplits: 1).first?.trimmingCharacters(in: .whitespaces) ?? ""
                if !name.isEmpty, !name.contains("..") { tables.append(name) }
            } else if inList, !trimmed.isEmpty, !trimmed.hasPrefix("#") {
                inList = false
            }
        }
        return tables
    }

    static func entries(_ text: String) -> [String] {
        var out: [String] = [], body = false
        for line in text.split(whereSeparator: \.isNewline) {
            if !body {
                body = line.trimmingCharacters(in: .whitespaces) == "..."
                continue
            }
            guard !line.hasPrefix("#") else { continue }
            let columns = line.split(separator: "\t", omittingEmptySubsequences: false)
            out.append(String(columns[0]))
            if columns.count > 1 { out.append(String(columns[1])) }
        }
        return out
    }
}

enum Pinyin {
    static let syllables = RedactionWords.pinyin.union(["biang", "cei", "dei", "nia", "tei", "zhei"]).subtracting(erased)
    static let erased: Set<String> = ["hm", "m", "n", "ng"]
    static let abbreviations: [(pattern: String, template: String)] = [("^([a-z]).+$", "$1"), ("^([zcs]h).+$", "$1")]
    static let algebra: [(pattern: String, template: String)] = [
        ("^([nl])ve$", "$1ue"), ("^([jqxy])u", "$1v"), ("^([nl])ue$", "$1ve"), ("^([jqxy])v", "$1u"),
        ("([zcs])h(a|e|i|u|ai|ei|an|en|ou|uo|ua|un|ui|uan|uai|uang|ang|eng|ong)$", "h$1$2"), ("([zcs])h([aeiu])$", "$1$2h"),
        ("^([wghk])ai$", "$1ia"), ("([wfghkz])ei$", "$1ie"), ("([jqx])ie$", "$1ei"), ("([rtypsdghklzcbnm])ao$", "$1oa"),
        ("([ypfm])ou$", "$1uo"), ("([wrtypsdfghklzcbnm])ang$", "$1nag"), ("([wrtypsdfghklzcbnm])ang$", "$1agn"),
        ("([wrtpsdfghklzcbnm])eng$", "$1neg"), ("([wrtpsdfghklzcbnm])eng$", "$1egn"), ("([qtypdjlxbnm])ing$", "$1nig"),
        ("([qtypdjlxbnm])ing$", "$1ign"), ("([rtysdghklzcn])ong$", "$1nog"), ("([rtysdghklzcn])ong$", "$1ogn"),
        ("([qtpdjlxbnm])iao$", "$1ioa"), ("([qtpdjlxbnm])iao$", "$1oia"), ("([rtsghkzc])ui$", "$1iu"), ("([qjlxnm])iu$", "$1ui"),
        ("([qjlxn])iang$", "$1aing"), ("([qjlxn])iang$", "$1inag"), ("([g|k|h|zh|sh])ua$", "$1au"), ("([g|h|k|zh|ch|sh])uai$", "$1aui"),
        ("([qrtysdghjklzxcn])uan$", "$1aun"), ("([nlyjqx])ue$", "$1eu"), ("([g|h|k|zh|ch|sh])uang$", "$1aung"),
        ("([g|h|k|zh|ch|sh])uang$", "$1uagn"), ("([g|h|k|zh|ch|sh])uang$", "$1unag"), ("([g|h|k|zh|ch|sh])uang$", "$1augn"),
        ("([jqx])iong$", "$1inog"), ("([jqx])iong$", "$1oing"), ("([jqx])iong$", "$1iogn"), ("([jqx])iong$", "$1oign"),
        ("([rtsdghkzc])o(u|ng)$", "$1o"), ("(.+)ong$", "$1on"), ("([tl])eng$", "$1en"), ("([qwrtypsdfghjklzxcbnm])([aeio])ng$", "$1ng"),
    ]
    static let initials: Set<String> = Set("b p m f d t n l g k h j q x zh ch sh r z c s y w".split(separator: " ").map(String.init))

    struct Reading: Sendable {
        let spellings: Set<String>
        let prefixes: Set<String>
        let longest: Int

        init(fuzzy: [String], scheme: PinyinScheme = .full) {
            var out = Pinyin.syllables
            if scheme.isShuangpin {
                let rules = FuzzyPinyin.pairs.filter { fuzzy.contains($0.id) }.flatMap(\.rules) + scheme.algebra
                out = SpellingAlgebra.apply(rules, to: out)
            } else {
                for (pattern, template) in FuzzyPinyin.derivations(fuzzy) + Pinyin.algebra {
                    let regex = try! NSRegularExpression(pattern: pattern)
                    for spelling in out {
                        let range = NSRange(location: 0, length: (spelling as NSString).length)
                        guard regex.firstMatch(in: spelling, range: range) != nil else { continue }
                        out.insert(regex.stringByReplacingMatches(in: spelling, range: range, withTemplate: template))
                    }
                }
            }
            spellings = out
            prefixes = Set(out.flatMap { spelling in (1...spelling.count).map { String(spelling.prefix($0)) } })
            longest = out.map(\.count).max() ?? 6
        }
    }

    static func reading(fuzzy: [String], scheme: PinyinScheme = .full) -> Reading {
        let pairs = FuzzyPinyin.known(fuzzy)
        let key = [scheme.rawValue] + pairs
        if let made = readings.withLock({ $0[key] }) { return made }
        let made = Reading(fuzzy: pairs, scheme: scheme)
        readings.withLock { $0[key] = made }
        return made
    }
    private static let readings = Locked<[[String]: Reading]>(initialState: [:])

    static var spellings: Set<String> { reading(fuzzy: []).spellings }

    static func isPinyin(_ letters: String, fuzzy: [String] = [], scheme: PinyinScheme = .full) -> Bool {
        let reading = reading(fuzzy: fuzzy, scheme: scheme)
        let s = Array(letters)
        return splits(s, reading, allowing: { reading.spellings.contains($0) })
            || !scheme.isShuangpin && s.count <= 4
            && splits(s, reading, allowing: { reading.spellings.contains($0) || initials.contains($0) })
    }

    static func isPinyinBeingTyped(_ letters: String, fuzzy: [String] = [], scheme: PinyinScheme = .full) -> Bool {
        isPinyin(letters, fuzzy: fuzzy, scheme: scheme) || endsInASpellingBegun(letters, fuzzy: fuzzy, scheme: scheme)
    }

    static func endsInASpellingBegun(_ letters: String, fuzzy: [String] = [], scheme: PinyinScheme = .full) -> Bool {
        let reading = reading(fuzzy: fuzzy, scheme: scheme)
        let s = Array(letters)
        return (0..<s.count).contains { cut in
            (cut == 0 || splits(Array(s[..<cut]), reading, allowing: { reading.spellings.contains($0) }))
                && reading.prefixes.contains(String(s[cut...]))
        }
    }

    private static func splits(_ s: [Character], _ reading: Reading, allowing: (String) -> Bool) -> Bool {
        guard !s.isEmpty else { return false }
        var reachable = [Bool](repeating: false, count: s.count + 1)
        reachable[0] = true
        for start in 0..<s.count where reachable[start] {
            for length in 1...min(reading.longest, s.count - start) where allowing(String(s[start..<(start + length)])) {
                reachable[start + length] = true
            }
        }
        return reachable[s.count]
    }
}

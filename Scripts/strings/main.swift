import Foundation

let root = URL(fileURLWithPath: FileManager.default.currentDirectoryPath).resolvingSymlinksInPath()

struct Arguments {
    var check = false
    var sources: [String] = []
    var catalog = "Resources/Localizable.xcstrings"
    var bases: [String] = []
    var moveToBase = false
    var merge: String?
}

func usageError(_ message: String) -> Never {
    print("strings: \(message)")
    print("usage: strings [--check] [--sources DIR]... [--catalog FILE] [--base FILE]... [--move-to-base] [--merge OUT]")
    exit(2)
}

let arguments: Arguments = {
    var parsed = Arguments()
    var rest = CommandLine.arguments.dropFirst()
    func value(_ flag: String) -> String {
        guard let value = rest.popFirst() else { usageError("\(flag) needs a value") }
        return value
    }
    while let argument = rest.popFirst() {
        switch argument {
        case "--check": parsed.check = true
        case "--sources": parsed.sources.append(value(argument))
        case "--catalog": parsed.catalog = value(argument)
        case "--base": parsed.bases.append(value(argument))
        case "--move-to-base": parsed.moveToBase = true
        case "--merge": parsed.merge = value(argument)
        default: usageError("unknown argument \(argument)")
        }
    }
    if parsed.sources.isEmpty { parsed.sources = ["Sources"] }
    return parsed
}()

func url(_ path: String) -> URL { URL(fileURLWithPath: path, relativeTo: root).standardizedFileURL.resolvingSymlinksInPath() }

func shown(_ url: URL) -> String {
    let path = url.standardizedFileURL.resolvingSymlinksInPath().path
    return path.hasPrefix(root.path + "/") ? String(path.dropFirst(root.path.count + 1)) : path
}

let catalogURL = url(arguments.catalog)
let check = arguments.check

struct Literal {
    var format = ""
    var interpolations: [[Token]] = []
}

enum Token {
    case identifier(String)
    case punctuation(UInt8)
    case string(Literal)
}

struct Located {
    var token: Token
    var line: Int
}

struct Lexer {
    let bytes: [UInt8]
    var index = 0
    var line: Int

    init(_ bytes: [UInt8], line: Int = 1) {
        self.bytes = bytes
        self.line = line
    }

    func peek(_ offset: Int = 0) -> UInt8? { index + offset < bytes.count ? bytes[index + offset] : nil }

    func isIdentifier(_ byte: UInt8) -> Bool {
        (byte >= 0x61 && byte <= 0x7A) || (byte >= 0x41 && byte <= 0x5A) || (byte >= 0x30 && byte <= 0x39) || byte == 0x5F || byte >= 0x80
    }

    mutating func tokens(closing: Bool = false) throws -> [Located] {
        var out: [Located] = []
        var depth = 0
        while let byte = peek() {
            switch byte {
            case 0x0A: line += 1; index += 1
            case 0x20, 0x09, 0x0D: index += 1
            case 0x2F where peek(1) == 0x2F:
                while let b = peek(), b != 0x0A { index += 1 }
            case 0x2F where peek(1) == 0x2A:
                index += 2
                var nesting = 1
                while nesting > 0, let b = peek() {
                    if b == 0x2F, peek(1) == 0x2A { nesting += 1; index += 2 } else if b == 0x2A, peek(1) == 0x2F { nesting -= 1; index += 2 } else {
                        if b == 0x0A { line += 1 }
                        index += 1
                    }
                }
            case 0x22,
                 0x23 where isStringStart():
                let start = line
                out.append(Located(token: .string(try string()), line: start))
            case _ where isIdentifier(byte):
                var name: [UInt8] = []
                while let b = peek(), isIdentifier(b) { name.append(b); index += 1 }
                out.append(Located(token: .identifier(String(decoding: name, as: UTF8.self)), line: line))
            default:
                index += 1
                if byte == 0x28 { depth += 1 }
                if byte == 0x29 {
                    if closing && depth == 0 { return out }
                    depth -= 1
                }
                out.append(Located(token: .punctuation(byte), line: line))
            }
        }
        if closing { throw LexError.unterminated(line) }
        return out
    }

    func isStringStart() -> Bool {
        var offset = 0
        while peek(offset) == 0x23 { offset += 1 }
        return peek(offset) == 0x22
    }

    mutating func string() throws -> Literal {
        var hashes = 0
        while peek() == 0x23 { hashes += 1; index += 1 }
        if peek() == 0x22, peek(1) == 0x22, peek(2) == 0x22 {
            index += 3
            return try multiline(hashes: hashes)
        }
        index += 1
        var body: [UInt8] = []
        while true {
            guard let b = peek(), b != 0x0A else { throw LexError.unterminated(line) }
            if b == 0x5C, closesEscape(hashes) {
                body.append(contentsOf: bytes[index..<(index + 1 + hashes)])
                index += 1 + hashes
                if let next = peek() { body.append(next); index += 1 }
                if body.last == 0x28 { try skipInterpolation(into: &body) }
                continue
            }
            if b == 0x22, closes(hashes, from: index + 1) {
                index += 1 + hashes
                break
            }
            body.append(b)
            index += 1
        }
        return try Lexer.literal(body, hashes: hashes, line: line)
    }

    mutating func multiline(hashes: Int) throws -> Literal {
        while let b = peek(), b != 0x0A { index += 1 }
        index += 1
        line += 1
        let first = line
        var raw: [UInt8] = []
        while true {
            guard let b = peek() else { throw LexError.unterminated(line) }
            if b == 0x5C, closesEscape(hashes) {
                raw.append(contentsOf: bytes[index..<(index + 1 + hashes)])
                index += 1 + hashes
                if let next = peek() { raw.append(next); index += 1; if next == 0x0A { line += 1 } }
                if raw.last == 0x28 { try skipInterpolation(into: &raw) }
                continue
            }
            if b == 0x22, peek(1) == 0x22, peek(2) == 0x22, closes(hashes, from: index + 3) {
                index += 3 + hashes
                break
            }
            if b == 0x0A { line += 1 }
            raw.append(b)
            index += 1
        }
        var lines = raw.split(separator: 0x0A, omittingEmptySubsequences: false).map(Array.init)
        let indentation = lines.removeLast()
        let body = lines.map { $0.starts(with: indentation) ? Array($0.dropFirst(indentation.count)) : $0 }
        return try Lexer.literal(Array(body.joined(separator: [0x0A])), hashes: hashes, line: first)
    }

    func closesEscape(_ hashes: Int) -> Bool { (0..<hashes).allSatisfy { peek(1 + $0) == 0x23 } }

    func closes(_ hashes: Int, from start: Int) -> Bool {
        (0..<hashes).allSatisfy { start + $0 < bytes.count && bytes[start + $0] == 0x23 }
    }

    mutating func skipInterpolation(into body: inout [UInt8]) throws {
        var inner = Lexer(Array(bytes[index...]), line: line)
        _ = try inner.tokens(closing: true)
        body.append(contentsOf: bytes[index..<(index + inner.index)])
        index += inner.index
        line = inner.line
    }

    static func literal(_ body: [UInt8], hashes: Int, line: Int) throws -> Literal {
        var literal = Literal()
        var text: [UInt8] = []
        func flush() {
            literal.format += String(decoding: text, as: UTF8.self).replacingOccurrences(of: "%", with: "%%")
            text = []
        }
        var i = 0
        while i < body.count {
            let b = body[i]
            guard b == 0x5C, (0..<hashes).allSatisfy({ i + 1 + $0 < body.count && body[i + 1 + $0] == 0x23 }) else {
                text.append(b)
                i += 1
                continue
            }
            i += 1 + hashes
            guard i < body.count else { break }
            let escaped = body[i]
            i += 1
            switch escaped {
            case 0x6E: text.append(0x0A)
            case 0x74: text.append(0x09)
            case 0x72: text.append(0x0D)
            case 0x30: text.append(0x00)
            case 0x22, 0x27, 0x5C: text.append(escaped)
            case 0x75:
                guard let close = body[i...].firstIndex(of: 0x7D),
                      let value = UInt32(String(decoding: body[(i + 1)..<close], as: UTF8.self), radix: 16),
                      let scalar = Unicode.Scalar(value) else { throw LexError.badEscape(line) }
                text.append(contentsOf: Array(String(Character(scalar)).utf8))
                i = close + 1
            case 0x28:
                flush()
                var inner = Lexer(Array(body[i...]), line: line)
                literal.interpolations.append(try inner.tokens(closing: true).map(\.token))
                literal.format += "%@"
                i += inner.index
            case 0x0A: break
            case 0x20, 0x09:
                while i < body.count, body[i] == 0x20 || body[i] == 0x09 { i += 1 }
                if i < body.count, body[i] == 0x0A { i += 1 } else { throw LexError.badEscape(line) }
            default: throw LexError.badEscape(line)
            }
        }
        flush()
        return literal
    }
}

enum LexError: Error {
    case unterminated(Int)
    case badEscape(Int)
}

struct Use {
    var chinese: String
    var english: String
    var key: String?
    var file: String
    var line: Int
    var location: String { "\(file):\(line)" }
}

struct Unreadable {
    var location: String
    var reason: String
}

var uses: [Use] = []
var unreadable: [Unreadable] = []

func scan(_ tokens: [Located], file: String) {
    for (i, located) in tokens.enumerated() {
        if case let .string(literal) = located.token {
            for code in literal.interpolations { scan(code.map { Located(token: $0, line: located.line) }, file: file) }
        }
        guard case .identifier("tr") = located.token, i + 1 < tokens.count, case .punctuation(0x28) = tokens[i + 1].token else { continue }
        if i > 0, case .identifier("func") = tokens[i - 1].token { continue }
        let location = "\(file):\(located.line)"
        func punctuation(at j: Int, _ byte: UInt8) -> Bool {
            guard j < tokens.count, case let .punctuation(found) = tokens[j].token else { return false }
            return found == byte
        }
        func argument(at j: Int) -> (Literal, Int)? {
            guard j < tokens.count, case var .string(literal) = tokens[j].token else { return nil }
            var next = j + 1
            while punctuation(at: next, 0x2B), next + 1 < tokens.count, case let .string(more) = tokens[next + 1].token {
                literal.format += more.format
                literal.interpolations += more.interpolations
                next += 2
            }
            return (literal, next)
        }
        guard let (chinese, comma) = argument(at: i + 2), punctuation(at: comma, 0x2C),
              let (english, end) = argument(at: comma + 1) else {
            unreadable.append(Unreadable(location: location, reason: "not two string literals"))
            continue
        }
        var key: String?
        if punctuation(at: end, 0x29) {
        } else if punctuation(at: end, 0x2C), end + 1 < tokens.count, case .identifier("key") = tokens[end + 1].token,
                  punctuation(at: end + 2, 0x3A), let (keyLiteral, close) = argument(at: end + 3), keyLiteral.interpolations.isEmpty,
                  punctuation(at: close, 0x29) {
            key = keyLiteral.format.replacingOccurrences(of: "%%", with: "%")
        } else {
            unreadable.append(Unreadable(location: location, reason: "not two string literals"))
            continue
        }
        uses.append(Use(chinese: chinese.format, english: english.format, key: key, file: file, line: located.line))
    }
}

let files = arguments.sources.flatMap { folder in
    (FileManager.default.enumerator(at: url(folder), includingPropertiesForKeys: nil)?.compactMap { $0 as? URL } ?? [])
        .filter { $0.pathExtension == "swift" && !$0.lastPathComponent.hasSuffix("SelfTest.swift") }
        .map { (shown($0), $0) }
}.sorted { $0.0 < $1.0 }
for (file, location) in files {
    let data = FileManager.default.contents(atPath: location.path) ?? Data()
    var lexer = Lexer(Array(data))
    do {
        scan(try lexer.tokens(), file: file)
    } catch LexError.unterminated(let line), LexError.badEscape(let line) {
        unreadable.append(Unreadable(location: "\(file):\(line)", reason: "can't read this file from here on"))
    } catch {}
}

func key(_ use: Use) -> String { use.key ?? use.english }

var firstUse: [String: Use] = [:]
var order: [String] = []
var meanings: [String: [String: Use]] = [:]
for use in uses {
    let key = key(use)
    if firstUse[key] == nil { firstUse[key] = use; order.append(key) }
    if meanings[key, default: [:]][use.chinese] == nil { meanings[key, default: [:]][use.chinese] = use }
    if use.key != nil, let first = firstUse[key], first.english != use.english {
        meanings[key, default: [:]]["(English: \(use.english))"] = use
    }
}
let conflicts = order.filter { (meanings[$0]?.count ?? 0) > 1 }

func readCatalog(_ url: URL) -> [String: Any] {
    guard let data = FileManager.default.contents(atPath: url.path) else {
        return ["sourceLanguage": "en", "version": "1.0", "strings": [String: Any]()]
    }
    guard let read = try? JSONSerialization.jsonObject(with: data) as? [String: Any] else {
        print("error: \(url.path) isn't a String Catalog (JSON)")
        exit(1)
    }
    return read
}

func write(_ catalog: [String: Any], to url: URL) throws {
    var json = try JSONSerialization.data(withJSONObject: catalog, options: [.prettyPrinted, .sortedKeys, .withoutEscapingSlashes])
    json.append(0x0A)
    if json != FileManager.default.contents(atPath: url.path) { try json.write(to: url) }
}

var catalog = readCatalog(catalogURL)
var strings = catalog["strings"] as? [String: Any] ?? [:]

var base: [String: [String: Any]] = [:]
for path in arguments.bases {
    let entries = readCatalog(url(path))["strings"] as? [String: [String: Any]] ?? [:]
    base.merge(entries) { first, _ in first }
}

if let out = arguments.merge {
    var merged = base
    var twice: [String] = []
    for (key, value) in strings {
        let entry = value as? [String: Any] ?? [:]
        if let other = merged[key] {
            if isStale(entry) { continue }
            if !isStale(other) { twice.append(key); continue }
        }
        merged[key] = entry
    }
    guard twice.isEmpty else {
        print("strings: \(twice.count) keys in both \(shown(catalogURL)) and \(arguments.bases.joined(separator: ", ")):")
        for key in twice.sorted() { print("  \"\(key)\"") }
        exit(1)
    }
    catalog["strings"] = merged
    try write(catalog, to: url(out))
    exit(0)
}

let shipped = Set(strings.values.flatMap { (($0 as? [String: Any])?["localizations"] as? [String: Any])?.keys ?? [String: Any]().keys })
    .subtracting(["en"]).sorted()

func comment(_ use: Use) -> String { use.chinese }

func isStale(_ entry: [String: Any]) -> Bool { entry["extractionState"] as? String == "stale" }

func englishValue(_ entry: [String: Any]) -> String? {
    (((entry["localizations"] as? [String: Any])?["en"] as? [String: Any])?["stringUnit"] as? [String: Any])?["value"] as? String
}

func hasTranslation(_ entry: [String: Any], _ language: String) -> Bool {
    guard let localization = (entry["localizations"] as? [String: Any])?[language] as? [String: Any] else { return false }
    if let unit = localization["stringUnit"] as? [String: Any] { return !((unit["value"] as? String) ?? "").isEmpty }
    return localization["variations"] != nil
}

func inBase(_ key: String) -> Bool {
    guard let entry = base[key], !isStale(entry) else { return false }
    return firstUse[key]!.key == nil || englishValue(entry) == firstUse[key]!.english
}

let inUse = Set(order)
let ours = order.filter { !inBase($0) }
var twice = order.filter { inBase($0) && !isStale(strings[$0] as? [String: Any] ?? ["extractionState": "stale"]) }
var missing: [String] = []
var untranslated: [String: [String]] = [:]
for key in ours {
    guard let entry = strings[key] as? [String: Any], !isStale(entry),
          firstUse[key]!.key == nil || englishValue(entry) == firstUse[key]!.english else { missing.append(key); continue }
    for language in shipped where !hasTranslation(entry, language) { untranslated[language, default: []].append(key) }
}
let unused = strings.keys.filter { !inUse.contains($0) && !isStale(strings[$0] as? [String: Any] ?? [:]) }.sorted()

func report() {
    print("\(order.count) keys in use (\(uses.count) calls), \(strings.count) in the catalog; shipped languages: \(["en"] + shipped)")
    if !conflicts.isEmpty {
        print("\n\(conflicts.count) English texts with more than one Chinese text (give all but one a key of their own: tr(_:_:key:)):")
        for key in conflicts {
            print("  \"\(key)\"")
            for (chinese, use) in meanings[key]!.sorted(by: { $0.value.location < $1.value.location }) {
                print("      \"\(chinese)\"  \(use.location)")
            }
        }
    }
    if !twice.isEmpty {
        print("\n\(twice.count) keys in this catalog and \(arguments.bases.joined(separator: ", ")) both (that one's are used; "
              + "make strings moves the translations only this one has there, and removes the keys here, when the core is "
              + "a folder of this package; else move them by hand):")
        for key in twice { print("  \"\(key)\"  \(firstUse[key]!.location)") }
    }
    if !unreadable.isEmpty {
        print("\n\(unreadable.count) tr calls not read (\(Set(unreadable.map(\.reason)).sorted().joined(separator: ", "))):")
        for call in unreadable { print("  \(call.location): \(call.reason)") }
    }
}

if check {
    report()
    var failed = !conflicts.isEmpty || !twice.isEmpty
    if !missing.isEmpty {
        failed = true
        print("\n\(missing.count) keys missing from the catalog, or out of date there (run make strings):")
        for key in missing { print("  \"\(key)\"  \(firstUse[key]!.location)") }
    }
    for language in shipped where !(untranslated[language] ?? []).isEmpty {
        failed = true
        print("\n\(untranslated[language]!.count) keys without a \(language) translation:")
        for key in untranslated[language]! { print("  \"\(key)\"  \(firstUse[key]!.location)") }
    }
    if !unused.isEmpty { print("\n\(unused.count) keys no longer used (make strings marks them stale)") }
    print(failed ? "\nstrings-check: FAILED" : "\nstrings-check: OK")
    exit(failed ? 1 : 0)
}

var added = 0, staled = 0, revived = 0, moved = 0
if arguments.moveToBase && !twice.isEmpty {
    var bases = arguments.bases.map { (url: url($0), catalog: readCatalog(url($0))) }
    for key in twice {
        guard let i = bases.firstIndex(where: { base in
            ((base.catalog["strings"] as? [String: Any])?[key] as? [String: Any]).map { !isStale($0) } ?? false
        }) else { continue }
        var entries = bases[i].catalog["strings"] as? [String: Any] ?? [:]
        var entry = entries[key] as? [String: Any] ?? [:]
        var localizations = entry["localizations"] as? [String: Any] ?? [:]
        let mine = (strings[key] as? [String: Any])?["localizations"] as? [String: Any] ?? [:]
        for (language, localization) in mine where !hasTranslation(entry, language) { localizations[language] = localization }
        if !localizations.isEmpty { entry["localizations"] = localizations }
        entries[key] = entry
        bases[i].catalog["strings"] = entries
        strings[key] = nil
        moved += 1
    }
    for base in bases { try write(base.catalog, to: base.url) }
    twice.removeAll { strings[$0] == nil }
}
for key in ours {
    let use = firstUse[key]!
    var entry = strings[key] as? [String: Any]
        ?? base[key].flatMap { $0["localizations"] }.map { ["localizations": $0] as [String: Any] } ?? [:]
    if strings[key] == nil { added += 1 }
    if isStale(entry) { entry["extractionState"] = nil; revived += 1 }
    entry["comment"] = comment(use)
    if use.key != nil {
        var localizations = entry["localizations"] as? [String: Any] ?? [:]
        localizations["en"] = ["stringUnit": ["state": "translated", "value": use.english]]
        entry["localizations"] = localizations
    }
    strings[key] = entry
}
for key in unused {
    var entry = strings[key] as? [String: Any] ?? [:]
    entry["extractionState"] = "stale"
    strings[key] = entry
    staled += 1
}
catalog["strings"] = strings
try write(catalog, to: catalogURL)
report()
let movedNote = arguments.bases.isEmpty ? "" : ", \(moved) moved to \(arguments.bases.joined(separator: ", "))"
print("\nmake strings: \(added) added, \(staled) marked stale, \(revived) used again\(movedNote); \(shown(catalogURL))")

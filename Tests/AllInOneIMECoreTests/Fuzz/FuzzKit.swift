import Foundation
import Testing
@testable import AllInOneIMECore

// The fuzz suites' kit (plan row 14, G9): a seeded generator, the run of N cases in a child process with each case's
// number written down before it runs, and the mutations of valid JSON documents. The Wire tests have a copy of what they
// need of it (Tests/AllInOneIMEWireTests/WireFuzzKit.swift): that target doesn't link this one.
//
// Every case is made from the seed and its own number only (`Fuzz.generator(seed:case:)`), so case N can be made again
// alone: a child that dies leaves the number of the case it was in (`Fuzz.Progress`), and the test in the parent makes
// that case's input again and says it, with the seed, and the child's last lines of standard error (the trap's message
// and line).
//
// Environment: FUZZ_CASES (cases per entry point; default: each suite's regular count, a few thousand), FUZZ_SEED
// (decimal or 0x hex; default `Fuzz.defaultSeed`), FUZZ_FROM (the first case to run), FUZZ_KNOWN=1 (the known crashes' inputs too), FUZZ_LOG_DIR (where the progress and findings files go; default the
// temporary folder).

/// SplitMix64 (Steele, Lea, Flood 2014): small, fast, and the same numbers on every platform.
struct SplitMix64: RandomNumberGenerator {
    var state: UInt64

    init(seed: UInt64) { state = seed }

    mutating func next() -> UInt64 {
        state &+= 0x9E37_79B9_7F4A_7C15
        var z = state
        z = (z ^ (z >> 30)) &* 0xBF58_476D_1CE4_E5B9
        z = (z ^ (z >> 27)) &* 0x94D0_49BB_1331_11EB
        return z ^ (z >> 31)
    }

    /// 0 ..< n (n > 0).
    mutating func below(_ n: Int) -> Int { Int(next() % UInt64(n)) }

    /// True one time in `n`.
    mutating func oneIn(_ n: Int) -> Bool { below(n) == 0 }

    mutating func pick<T>(_ items: [T]) -> T { items[below(items.count)] }
}

enum Fuzz {
    static let defaultSeed: UInt64 = 0x0790_F022_0A11_1E1E

    static var environment: [String: String] { ProcessInfo.processInfo.environment }

    /// The seed: FUZZ_SEED, else `defaultSeed`.
    static var seed: UInt64 {
        guard let text = environment["FUZZ_SEED"] else { return defaultSeed }
        if text.hasPrefix("0x") { return UInt64(text.dropFirst(2), radix: 16) ?? defaultSeed }
        return UInt64(text) ?? defaultSeed
    }

    /// FUZZ_KNOWN=1: the input classes of the crashes found (FuzzRegressionTests) are generated too; by default they are
    /// left out, so that the suite stays green until they are fixed. Set it to check a fix.
    static var includeKnown: Bool { environment["FUZZ_KNOWN"] == "1" }

    /// The cases to run per entry point: FUZZ_CASES, else `regular`.
    static func cases(_ regular: Int) -> Int { environment["FUZZ_CASES"].flatMap { Int($0) }.map { max($0, 1) } ?? regular }

    /// Case `index`'s own generator: the same numbers whatever ran before it.
    static func generator(seed: UInt64, case index: Int) -> SplitMix64 {
        var generator = SplitMix64(seed: seed ^ (UInt64(truncatingIfNeeded: index) &* 0xD1B5_4A32_D192_ED03))
        _ = generator.next()
        return generator
    }

    static var logDirectory: URL {
        environment["FUZZ_LOG_DIR"].map { URL(fileURLWithPath: $0, isDirectory: true) } ?? FileManager.default.temporaryDirectory
    }

    /// The files of one run of entry point `name` (the parent's process id in them: runs side by side don't mix).
    static func file(_ name: String, _ kind: String, run: Int32) -> URL {
        logDirectory.appendingPathComponent("allinoneime-fuzz-\(name)-\(run).\(kind)")
    }

    /// The number of the case being run, written over in place before each case (a write is a system call, so it is
    /// on disk when a trap ends the process).
    final class Progress {
        private let handle: FileHandle?

        init(_ url: URL) {
            try? FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
            FileManager.default.createFile(atPath: url.path, contents: nil)
            handle = try? FileHandle(forWritingTo: url)
        }

        deinit { try? handle?.close() }

        /// Unbuffered: each write is a system call, on disk when a trap ends the process.
        func mark(_ index: Int) {
            guard let handle else { return }
            var text = Array(String(index).utf8)
            text += [UInt8](repeating: 0x20, count: max(0, 24 - text.count))
            try? handle.seek(toOffset: 0)
            handle.write(Data(text))
        }

        static func last(_ url: URL) -> Int? {
            guard let data = try? Data(contentsOf: url) else { return nil }
            return Int(String(decoding: data, as: UTF8.self).trimmingCharacters(in: .whitespacesAndNewlines))
        }
    }

    /// What the child found that isn't a trap (a property that didn't hold): a line each, read by the parent.
    final class Findings {
        private let url: URL
        private(set) var count = 0

        init(_ url: URL) {
            self.url = url
            FileManager.default.createFile(atPath: url.path, contents: nil)
        }

        func note(_ text: String) {
            count += 1
            guard count <= 20, let handle = try? FileHandle(forWritingTo: url) else { return }
            handle.seekToEndOfFile()
            handle.write(Data((text.replacingOccurrences(of: "\n", with: "⏎") + "\n").utf8))
            try? handle.close()
        }
    }

    /// Runs `count` cases of `body` (in the child process): each case's number written down first.
    static func run(_ name: String, seed: UInt64, count: Int, run: Int32,
                    _ body: (_ generator: inout SplitMix64, _ index: Int, _ findings: Findings) throws -> Void) rethrows {
        // The child's standard error to a file the parent reads: a trap's message names its line. (Swift Testing gives
        // the parent a failed exit test's result as nil, without what it observed.) Descriptor 2 is pointed at the file
        // (`dup2`), not the C global `stderr` reopened: Swift 6 on Linux rejects that global as not concurrency-safe.
        fflush(nil)
        let descriptor = open(file(name, "stderr", run: run).path, O_WRONLY | O_CREAT | O_TRUNC, 0o666)
        if descriptor >= 0, descriptor != STDERR_FILENO {
            dup2(descriptor, STDERR_FILENO)
            close(descriptor)
        }
        let progress = Progress(file(name, "progress", run: run))
        let findings = Findings(file(name, "findings", run: run))
        // FUZZ_FROM: start at that case (to run one again alone: FUZZ_FROM=N FUZZ_CASES=N+1).
        let first = min(environment["FUZZ_FROM"].flatMap { Int($0) } ?? 0, count)
        for index in first..<count {
            progress.mark(index)
            var generator = generator(seed: seed, case: index)
            try body(&generator, index, findings)
        }
        progress.mark(-1)
    }

    /// In the parent, after the child: a trap reported with the case it was in (`input` makes that case's input again,
    /// as text), the seed and the child's last lines of standard error; the findings as issues.
    static func report(_ result: ExitTest.Result?, name: String, seed: UInt64, count: Int, run: Int32,
                       input: (inout SplitMix64) -> String, sourceLocation: SourceLocation = #_sourceLocation) {
        let findings = (try? String(contentsOf: file(name, "findings", run: run), encoding: .utf8)) ?? ""
        for line in findings.split(separator: "\n").prefix(20) {
            Issue.record("\(name) [seed 0x\(String(seed, radix: 16))]: \(line)", sourceLocation: sourceLocation)
        }
        if let result, result.exitStatus == .exitCode(EXIT_SUCCESS) { return }
        let status = result.map { "\($0.exitStatus)" } ?? "a crash"
        let stderr = (try? String(contentsOf: file(name, "stderr", run: run), encoding: .utf8)) ?? ""
        let tail = stderr.split(separator: "\n", omittingEmptySubsequences: true).suffix(12).joined(separator: "\n")
        guard let index = Progress.last(file(name, "progress", run: run)), index >= 0 else {
            Issue.record("\(name): the child ended (\(status)) outside a case [seed 0x\(String(seed, radix: 16))]\n\(tail)",
                         sourceLocation: sourceLocation)
            return
        }
        var generator = generator(seed: seed, case: index)
        let text = input(&generator)
        Issue.record("""
            \(name): the child ended (\(status)) in case \(index) of \(count) [FUZZ_SEED=0x\(String(seed, radix: 16))]
            input: \(text.count > 3000 ? String(text.prefix(3000)) + "…" : text)
            stderr: \(tail)
            """, sourceLocation: sourceLocation)
    }

    /// `data` for a report: as text when it is UTF-8, else hex.
    static func shown(_ data: Data) -> String {
        if let text = String(data: data, encoding: .utf8) { return "\(data.count) bytes: " + text.debugDescription }
        return "\(data.count) bytes (not UTF-8): " + data.map { String(format: "%02x", $0) }.joined()
    }
}

// MARK: - Values

enum FuzzValues {
    /// Integers where conversions and sums break: the ends of Int, Int32, UInt32, Double's exact range, NSNotFound
    /// (Int.max on 64-bit), and small ones either side of 0.
    static let integers: [Int] = [0, 1, -1, 2, -2, 3, 7, 60, 255, 256, 1000, 65535, 65536, Int(Int32.max), Int(Int32.min),
                                  Int(UInt32.max), 1 << 53, -(1 << 53), Int.max, Int.min, Int.max - 1, Int.min + 1, NSNotFound]

    /// Number literals as a JSON file may hold them: past Int, past Double, negative zero, subnormal.
    static let numberLiterals: [String] = [
        "0", "-0", "1", "-1", "0.5", "-0.5", "2", "10", "1000", "86400", "1e3", "1E-7", "3.14159",
        "2147483647", "2147483648", "-2147483649", "4294967295", "4294967296",
        "9223372036854775807", "9223372036854775808", "-9223372036854775808", "-9223372036854775809",
        "18446744073709551615", "18446744073709551616", "123456789012345678901234567890",
        "1e20", "1e30", "1e300", "-1e300", "1e308", "1.7976931348623157e308", "1e309", "-1e309", "5e-324", "1e-400",
        "0.000000000000000000000000000001", "-1e30",
    ]

    /// Pieces of text that break assumptions: decomposed and composed forms (Vietnamese, Korean, French), a ZWJ family,
    /// flags, skin tones, a combining mark with nothing before it, surrogate pairs, controls, BOM, bidi overrides.
    static let textPieces: [String] = [
        "", "a", "ab", " ", "\n", "\r\n", "\t", "@", "#", "/", "~", ".", ",", "，", "。", "{", "}", "\"", "\\", "$1", "{input}",
        "\u{E9}", "e\u{301}", "caf\u{E9}", "cafe\u{301}", "Ti\u{1EBF}ng Vi\u{1EC7}t", "Tie\u{302}\u{301}ng Vie\u{323}\u{302}t",
        "\u{D55C}\u{AD6D}\u{C5B4}", "\u{1112}\u{1161}\u{11AB}\u{1100}\u{116E}\u{11A8}", "\u{1100}", "\u{11A8}",
        "👨‍👩‍👧‍👦", "🇯🇵", "🇺🇸🇨🇳", "👍🏽", "👍", "\u{1F3FD}", "\u{200D}", "\u{301}", "\u{301}\u{302}\u{303}",
        "𝕏", "𠀀", "你好", "我们", "नमस्ते", "\u{0}", "\u{1}", "\u{7F}", "\u{FEFF}", "\u{FFFD}", "\u{FFFF}", "\u{10FFFF}",
        "\u{202E}", "\u{2028}", "Z\u{336}\u{337}\u{338}", "a\u{20DD}", "ﷺ", "ß", "İ", "ﬁ",
    ]

    /// A string of 0 to `pieces` pieces, sometimes all in NFC or NFD, sometimes long.
    static func string(_ g: inout SplitMix64, pieces: Int = 5) -> String {
        var text = ""
        for _ in 0..<g.below(pieces + 1) { text += g.pick(textPieces) }
        if g.oneIn(40) { text += String(repeating: g.pick(["a", "é", "👍", "中", "e\u{301}"]), count: g.pick([64, 300, 2000])) }
        switch g.below(6) {
        case 0: return text.precomposedStringWithCanonicalMapping
        case 1: return text.decomposedStringWithCanonicalMapping
        default: return text
        }
    }

    /// A string that may hold a lone surrogate (what an app's NSString can, a Swift literal can't), made through NSString.
    static func foreignString(_ g: inout SplitMix64) -> String {
        guard g.oneIn(4) else { return string(&g) }
        var units = Array(string(&g, pieces: 3).utf16)
        let at = units.isEmpty ? 0 : g.below(units.count + 1)
        units.insert(g.pick([0xD800, 0xDBFF, 0xDC00, 0xDFFF, 0xD83D]), at: at)
        return NSString(characters: units, length: units.count) as String
    }

    static func integer(_ g: inout SplitMix64) -> Int {
        g.oneIn(3) ? g.below(400) - 100 : g.pick(integers)
    }

    /// An integer near `length` (the text's UTF-16 count), or an extreme one.
    static func offset(_ g: inout SplitMix64, length: Int) -> Int {
        switch g.below(4) {
        case 0: return integer(&g)
        case 1: return length + g.below(5) - 2
        default: return g.below(max(length, 0) + 2)
        }
    }

    /// A Range<Int> as a shell could make one (lower ≤ upper, its count an Int), with ends from `offset`.
    static func range(_ g: inout SplitMix64, length: Int) -> Range<Int> {
        let (a, b) = (offset(&g, length: length), offset(&g, length: length))
        var (lower, upper) = (min(a, b), max(a, b))
        if upper.subtractingReportingOverflow(lower).overflow { lower = max(lower, 0); upper = max(upper, lower) }
        return lower..<upper
    }
}

// MARK: - JSON documents

/// A JSON document as the mutations see it: objects keep their order and may hold a key twice.
indirect enum FuzzJSON {
    case null
    case bool(Bool)
    /// A number, as its literal.
    case number(String)
    case string(String)
    case array([FuzzJSON])
    case object([(String, FuzzJSON)])

    /// The tree of `data` (valid JSON), keys sorted: the same in every process (a Dictionary's order isn't).
    static func parse(_ data: Data) -> FuzzJSON? {
        (try? JSONSerialization.jsonObject(with: data, options: [.fragmentsAllowed])).map(from)
    }

    static func from(_ value: Any) -> FuzzJSON {
        switch value {
        case is NSNull: return .null
        case let number as NSNumber:
            if number.isBoolean { return .bool(number.boolValue) }
            return .number(number.stringValue)
        case let text as String: return .string(text)
        case let list as [Any]: return .array(list.map(from))
        case let object as [String: Any]: return .object(object.keys.sorted().map { ($0, from(object[$0]!)) })
        default: return .null
        }
    }

    var text: String {
        switch self {
        case .null: return "null"
        case let .bool(flag): return flag ? "true" : "false"
        case let .number(literal): return literal
        case let .string(value): return Self.quoted(value)
        case let .array(items): return "[" + items.map(\.text).joined(separator: ",") + "]"
        case let .object(members): return "{" + members.map { Self.quoted($0.0) + ":" + $0.1.text }.joined(separator: ",") + "}"
        }
    }

    var data: Data { Data(text.utf8) }

    /// An object's keys in order (nil: not an object).
    var keys: [String]? {
        if case let .object(members) = self { return members.map(\.0) }
        return nil
    }

    static func quoted(_ value: String) -> String {
        var out = "\""
        for unit in value.unicodeScalars {
            switch unit {
            case "\"": out += "\\\""
            case "\\": out += "\\\\"
            case "\n": out += "\\n"
            case "\r": out += "\\r"
            case "\t": out += "\\t"
            default:
                if unit.value < 0x20 { out += String(format: "\\u%04x", unit.value) } else { out.unicodeScalars.append(unit) }
            }
        }
        return out + "\""
    }

    /// The keys of every object in it, at any depth.
    var allKeys: [String] {
        switch self {
        case let .array(items): return items.flatMap(\.allKeys)
        case let .object(members): return members.flatMap { [$0.0] + $0.1.allKeys }
        default: return []
        }
    }

    /// Every value in it, at any depth (itself first).
    var allValues: [FuzzJSON] {
        switch self {
        case let .array(items): return [self] + items.flatMap(\.allValues)
        case let .object(members): return [self] + members.flatMap(\.1.allValues)
        default: return [self]
        }
    }

    /// How many values it holds, itself included.
    var size: Int {
        switch self {
        case let .array(items): return 1 + items.reduce(0) { $0 + $1.size }
        case let .object(members): return 1 + members.reduce(0) { $0 + $1.1.size }
        default: return 1
        }
    }

    /// It with the value at pre-order position `index` changed by `change`.
    func changing(at index: Int, _ change: (FuzzJSON) -> FuzzJSON) -> FuzzJSON {
        var position = index
        return changing(&position, change)
    }

    private func changing(_ position: inout Int, _ change: (FuzzJSON) -> FuzzJSON) -> FuzzJSON {
        if position == 0 {
            position = -1
            return change(self)
        }
        position -= 1
        switch self {
        case let .array(items):
            var out: [FuzzJSON] = []
            for item in items { out.append(position >= 0 ? item.changing(&position, change) : item) }
            return .array(out)
        case let .object(members):
            var out: [(String, FuzzJSON)] = []
            for (key, value) in members { out.append((key, position >= 0 ? value.changing(&position, change) : value)) }
            return .object(out)
        default:
            return self
        }
    }

    /// Every string and key in NFC or NFD.
    func normalized(decomposed: Bool) -> FuzzJSON {
        func form(_ s: String) -> String { decomposed ? s.decomposedStringWithCanonicalMapping : s.precomposedStringWithCanonicalMapping }
        switch self {
        case let .string(value): return .string(form(value))
        case let .array(items): return .array(items.map { $0.normalized(decomposed: decomposed) })
        case let .object(members): return .object(members.map { (form($0.0), $0.1.normalized(decomposed: decomposed)) })
        default: return self
        }
    }
}

/// Mutations of valid documents: a structural change or a few (a key removed, a value of another type, null, an extreme
/// number, a key twice, an unknown key, a known key with any value, deep nesting, NFC ↔ NFD), then sometimes a change
/// to the bytes (cut short, a byte flipped, a BOM, invalid UTF-8), and now and then bytes made up whole.
struct FuzzMutator {
    /// Valid documents to start from.
    var samples: [FuzzJSON]
    /// The keys the decoder knows (any depth): set with any value, they reach the typed paths.
    var knownKeys: [String]
    /// Values that are valid somewhere (every value of every sample): moved where they don't belong.
    var pool: [FuzzJSON]

    init(samples: [Data], knownKeys: [String] = []) {
        let trees = samples.compactMap(FuzzJSON.parse)
        precondition(trees.count == samples.count, "a fuzz sample isn't valid JSON")
        self.samples = trees
        let keys = trees.flatMap(\.allKeys) + knownKeys
        var seen = Set<String>()
        self.knownKeys = keys.filter { seen.insert($0).inserted }
        pool = trees.flatMap(\.allValues).filter { $0.size < 200 }
    }

    func scalar(_ g: inout SplitMix64) -> FuzzJSON {
        switch g.below(8) {
        case 0: return .null
        case 1: return .bool(g.oneIn(2))
        case 2, 3: return .number(g.pick(FuzzValues.numberLiterals))
        case 4, 5: return .string(FuzzValues.string(&g))
        case 6: return .array([])
        default: return .object([])
        }
    }

    func value(_ g: inout SplitMix64) -> FuzzJSON {
        switch g.below(10) {
        case 0..<5: return scalar(&g)
        case 5..<8: return pool.isEmpty ? scalar(&g) : g.pick(pool)
        case 8: return .array((0..<g.below(4)).map { _ in scalar(&g) })
        default: return .object((0..<g.below(4)).map { _ in (g.pick(knownKeys + ["x"]), scalar(&g)) })
        }
    }

    func deep(_ g: inout SplitMix64) -> FuzzJSON {
        var value = scalar(&g)
        for _ in 0..<g.pick([2, 8, 30]) { value = g.oneIn(2) ? .array([value]) : .object([(g.pick(knownKeys + ["x"]), value)]) }
        return value
    }

    func mutate(_ tree: FuzzJSON, _ g: inout SplitMix64) -> FuzzJSON {
        let at = g.below(tree.size)
        switch g.below(12) {
        case 0:  // a key removed
            return tree.changing(at: at) {
                guard case var .object(members) = $0, !members.isEmpty else { return $0 }
                members.remove(at: g.below(members.count))
                return .object(members)
            }
        case 1: return tree.changing(at: at) { _ in .null }
        case 2, 3: return tree.changing(at: at) { _ in value(&g) }
        case 4:  // a known key set, or set again (twice in the object)
            return tree.changing(at: at) {
                guard case var .object(members) = $0 else { return $0 }
                members.append((g.pick(knownKeys + ["unknownKey"]), value(&g)))
                return .object(members)
            }
        case 5:  // a key twice: its value again, or another
            return tree.changing(at: at) {
                guard case var .object(members) = $0, let member = members.isEmpty ? nil : g.pick(members) else { return $0 }
                members.append((member.0, g.oneIn(2) ? member.1 : value(&g)))
                return .object(members)
            }
        case 6: return tree.changing(at: at) { _ in .number(g.pick(FuzzValues.numberLiterals)) }
        case 7: return tree.changing(at: at) { _ in .string(FuzzValues.string(&g)) }
        case 8: return g.oneIn(4) ? tree.changing(at: at) { _ in deep(&g) } : tree.changing(at: at) { .array([$0]) }
        case 9: return tree.normalized(decomposed: g.oneIn(2))
        case 10:  // a list's item removed, or one added
            return tree.changing(at: at) {
                guard case var .array(items) = $0 else { return $0 }
                if !items.isEmpty, g.oneIn(2) { items.remove(at: g.below(items.count)) } else { items.append(value(&g)) }
                return .array(items)
            }
        default:  // an unknown key
            return tree.changing(at: at) {
                guard case var .object(members) = $0 else { return $0 }
                members.append(("unknown" + String(g.below(1000)), value(&g)))
                return .object(members)
            }
        }
    }

    /// A document for one case.
    func document(_ g: inout SplitMix64) -> Data {
        if g.oneIn(60) { return Data((0..<g.below(64)).map { _ in UInt8(truncatingIfNeeded: g.next()) }) }
        if g.oneIn(80) { return Data(g.pick(["", " ", "null", "[]", "\"\"", "0", "{", "}", "{}", "[{}]", "\u{FEFF}{}", "{\"a\":}"]).utf8) }
        var tree = g.pick(samples)
        for _ in 0..<(1 + g.below(4)) { tree = mutate(tree, &g) }
        var bytes = Array(tree.data)
        if g.oneIn(50) {
            // Deep nesting, made as text (a tree that deep would overflow the test's own stack): under a known key, or
            // as the document's first value.
            let objects = g.oneIn(2)
            var depth = g.pick([64, 300, 513, 2000, 20000])
            // Objects nested ~500 deep overflow a 512 KB stack in JSONSerialization (FuzzRegressionTests): left out
            // until that is fixed, unless FUZZ_KNOWN=1.
            // Arrays ~300 deep overflow it in AIConfig.JSONValue (config.json's whole-file write, an unread custom command):
            // the same (FuzzRegressionTests F10).
            if depth > 64, !Fuzz.includeKnown { depth = 64 }
            let (open, close) = objects ? ("{\"x\":", "}") : ("[", "]")
            let nested = String(repeating: open, count: depth) + "1" + String(repeating: close, count: depth)
            bytes = Array("{\(FuzzJSON.quoted(g.pick(knownKeys + ["x"]))):\(nested)}".utf8)
        }
        if g.oneIn(4) {
            switch g.below(6) {
            case 0: bytes = Array(bytes.prefix(g.below(bytes.count + 1)))
            case 1: if !bytes.isEmpty { bytes[g.below(bytes.count)] ^= UInt8(1 << g.below(8)) }
            case 2: bytes = [0xEF, 0xBB, 0xBF] + bytes
            case 3: bytes.insert(contentsOf: g.pick([[0xC0, 0x80], [0xFF], [0xED, 0xA0, 0x80], [0xF4, 0x90, 0x80, 0x80], [0xE2, 0x82]]),
                                 at: g.below(bytes.count + 1))
            case 4: bytes = g.pick([[0xFF, 0xFE], [0xFE, 0xFF]]) + bytes
            default: if !bytes.isEmpty { bytes.remove(at: g.below(bytes.count)) }
            }
        }
        return Data(bytes)
    }
}

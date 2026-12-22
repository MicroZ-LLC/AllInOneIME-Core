import AllInOneIMETestSupport
import Foundation
import Testing
@testable import AllInOneIMECore

private struct HistoryRandom {
    var state: UInt64
    mutating func next() -> UInt64 {
        state &+= 0x9E37_79B9_7F4A_7C15
        var z = state
        z = (z ^ (z >> 30)) &* 0xBF58_476D_1CE4_E5B9
        z = (z ^ (z >> 27)) &* 0x94D0_49BB_1331_11EB
        return z ^ (z >> 31)
    }
    mutating func below(_ n: Int) -> Int { Int(next() % UInt64(n)) }
    mutating func pick<T>(_ items: [T]) -> T { items[below(items.count)] }
    mutating func shuffled<T>(_ items: [T]) -> [T] {
        var rest = items, out: [T] = []
        while !rest.isEmpty { out.append(rest.remove(at: below(rest.count))) }
        return out
    }
}

private protocol HistoryMac {
    var config: Config { get }
    func use(drive: URL)
    func edit(at: Date, _ change: (inout Config) -> Void)
    func run(at: Date) throws -> (uploaded: Bool, changed: Bool)
}

extension ProbeMac: HistoryMac {
    fileprivate func run(at date: Date) throws -> (uploaded: Bool, changed: Bool) {
        let report = sync(at: date)
        return (!report.uploaded.isEmpty, !report.applied.isEmpty)
    }
}

extension OlderMac: HistoryMac {
    fileprivate func run(at date: Date) throws -> (uploaded: Bool, changed: Bool) {
        guard FileManager.default.fileExists(atPath: settingsURL.path) else { return (false, false) }
        let before = SyncedListKey.all.map { $0.items(config) }
        let uploaded = try sync(at: date)
        return (!uploaded.isEmpty, SyncedListKey.all.map { $0.items(config) } != before)
    }
}

private struct HistoryList {
    let list: SyncedListKey
    let finitePool: [String]?
    let neverRemoved: Set<String>

    var isCommands: Bool { list.key == ICloudSync.commandsKey }

    func unused(_ used: Set<String>, counter: Int) -> String? {
        if let finitePool { return finitePool.first { !used.contains($0) } }
        var rest = counter, name = "zz"
        repeat { name.append(Character(UnicodeScalar(UInt8(97 + rest % 26)))); rest /= 26 } while rest > 0
        return name
    }

    static let outputLanguages = HistoryList(
        list: SyncedListKey(
            key: "outputLanguages", start: ["en", "zh"], x: "ja", y: "fr", gone: "zh",
            prepare: { $0.outputLanguage = .english; $0.outputLanguages = [.english] },
            items: SyncedListKey.outputLanguages.items, add: SyncedListKey.outputLanguages.add,
            remove: SyncedListKey.outputLanguages.remove),
        finitePool: ["en", "zh", "ko", "ja", "fr"], neverRemoved: ["en"])

    static let inputLanguages = HistoryList(
        list: SyncedListKey(
            key: "inputLanguages", start: ["en", "zh"], x: "ko", y: "hi", gone: "zh",
            prepare: { $0.defaultInput = .english; $0.inputLanguages = [.english] },
            items: SyncedListKey.inputLanguages.items, add: SyncedListKey.inputLanguages.add,
            remove: SyncedListKey.inputLanguages.remove),
        finitePool: ["en", "zh", "fr", "ko", "hi"], neverRemoved: ["en"])

    static func open(_ list: SyncedListKey) -> HistoryList { HistoryList(list: list, finitePool: nil, neverRemoved: []) }

    static var rotation: [HistoryList] {
        [open(.commands), open(.hiddenWords), outputLanguages, inputLanguages,
         HistoryList(list: .fuzzyPinyin, finitePool: FuzzyPinyin.pairs.map(\.id), neverRemoved: []),
         open(.englishWords), open(.addedEnglishWords), open(.removedCandidates)]
    }
}

private struct Expected {
    var present: Bool
    var prompt: String
    var everRemoved = false
    var reachedANewerMac = true
}

private struct HistoryResult {
    var lost: [String] = [], back: [String] = [], version: [String] = []
    var differ = false, uploading = false
    var story = ""
    var failed: Bool { !lost.isEmpty || !back.isEmpty || !version.isEmpty || differ || uploading }
}

private struct History {
    let seed: Int
    let kind: HistoryList
    let world = ProbeWorld()
    let drive: URL
    let macs: [any HistoryMac]
    let olderIndex: Int?
    var random: HistoryRandom
    var offline: Set<Int> = []
    var expected: [String: Expected] = [:]
    var minute = 10.0
    var counter = 0
    var snapshots = 0
    var log: [String] = []

    var list: SyncedListKey { kind.list }

    init(seed: Int, macCount: Int, withOlderMac: Bool = false) throws {
        self.seed = seed
        kind = HistoryList.rotation[(seed - 1) % HistoryList.rotation.count]
        random = HistoryRandom(state: UInt64(seed) &* 7919 &+ UInt64(macCount) &* 104_729)
        drive = world.drive("history")
        let list = kind.list
        var made: [any HistoryMac] = []
        for index in 0..<macCount {
            made.append(ProbeMac(Self.name(index), in: world, drive: drive) { config in
                list.prepare(&config)
                guard index == 0 else { return }
                for item in list.start where !list.items(config).contains(item) { list.add(&config, item) }
            })
        }
        olderIndex = withOlderMac ? made.count : nil
        if withOlderMac { made.append(OlderMac(list, drive: drive)) }
        macs = made
        for round in 0..<2 {
            for (index, mac) in macs.enumerated() { _ = try mac.run(at: pt(Double(1 + round * 4) + Double(index) * 0.5)) }
        }
        for item in list.start { expected[item] = Expected(present: true, prompt: "do " + item) }
    }

    static func name(_ index: Int) -> String { String(UnicodeScalar(UInt8(65 + index))) }

    var isReady: Bool { macs.allSatisfy { Set(list.items($0.config)) == Set(list.start) } }

    func prompt(_ item: String, on mac: any HistoryMac) -> String? { mac.config.customCommands.first { $0.name == item }?.prompt }

    mutating func nextMinute() -> Double {
        minute += 1
        return minute
    }

    @discardableResult
    mutating func run(_ index: Int, at minute: Double) throws -> (uploaded: Bool, changed: Bool) {
        let outcome = try macs[index].run(at: pt(minute))
        if index != olderIndex { for item in list.items(macs[index].config) { expected[item]?.reachedANewerMac = true } }
        return outcome
    }

    mutating func change(_ index: Int, runsAway: Bool, _ apply: (inout Config) -> Void) throws {
        let mac = macs[index], at = nextMinute()
        mac.edit(at: pt(at)) { config in
            apply(&config)
            if let first = config.outputLanguages.first { config.outputLanguage = first }
            if let first = config.inputLanguages.first { config.defaultInput = first }
        }
        if runsAway && !offline.contains(index) {
            mac.use(drive: nowhere)
            try run(index, at: at + 0.25)
            mac.use(drive: drive)
            log.append("run-away")
        } else {
            try run(index, at: at + 0.25)
        }
    }

    var nowhere: URL { world.root.appendingPathComponent("nowhere/drive") }

    mutating func add(_ item: String, on index: Int, runsAway: Bool) throws {
        counter += 1
        let prompt = "version \(counter) of " + item
        let list = list, isCommands = kind.isCommands
        log.append("@\(Int(minute) + 1) \(Self.name(index))+\(item)")
        expected[item] = Expected(present: true, prompt: prompt, everRemoved: expected[item]?.everRemoved ?? false,
                                  reachedANewerMac: index != olderIndex)
        try change(index, runsAway: runsAway) { config in
            list.add(&config, item)
            if isCommands, let i = config.customCommands.firstIndex(where: { $0.name == item }) {
                config.customCommands[i].prompt = prompt
            }
        }
    }

    mutating func editSomething(on index: Int, choice: Int, runsAway: Bool) throws {
        let shown = list.items(macs[index].config)
        let gone = expected.filter { !$0.value.present }.keys.sorted().filter { !shown.contains($0) }
        let removable = shown.filter { item in
            !kind.neverRemoved.contains(item) && expected.contains { $0.key != item && $0.value.present }
        }
        if choice == 2, kind.isCommands, !shown.isEmpty {
            let item = random.pick(shown)
            counter += 1
            let prompt = "version \(counter) of " + item
            log.append("@\(Int(minute) + 1) \(Self.name(index))~\(item)=\(counter)")
            expected[item]?.present = true
            expected[item]?.prompt = prompt
            try change(index, runsAway: runsAway) { config in
                if let i = config.customCommands.firstIndex(where: { $0.name == item }) { config.customCommands[i].prompt = prompt }
            }
        } else if choice == 1 || choice == 2, !removable.isEmpty {
            let item = random.pick(removable)
            let list = list
            log.append("@\(Int(minute) + 1) \(Self.name(index))-\(item)")
            expected[item]?.present = false
            expected[item]?.everRemoved = true
            try change(index, runsAway: runsAway) { list.remove(&$0, item) }
        } else if choice == 3, !gone.isEmpty {
            try add(random.pick(gone), on: index, runsAway: runsAway)
        } else {
            counter += 1
            let used = Set(expected.keys).union(shown)
            if let item = kind.unused(used, counter: seed * 100 + counter) {
                try add(item, on: index, runsAway: runsAway)
            } else if !gone.isEmpty {
                try add(random.pick(gone), on: index, runsAway: runsAway)
            }
        }
    }

    mutating func sync(_ index: Int) throws {
        let at = nextMinute()
        try run(index, at: at)
        log.append("@\(Int(at)) \(Self.name(index))sync" + (offline.contains(index) ? "(offline)" : ""))
    }

    mutating func staleView() throws {
        let online = macs.indices.filter { !offline.contains($0) }
        guard online.count >= 2 else { return try sync(random.below(macs.count)) }
        let pair = random.shuffled(online)
        let (first, second) = (pair[0], pair[1])
        snapshots += 1
        let view = world.root.appendingPathComponent("view-\(snapshots)")
        probeCopyDrive(drive, view)
        log.append("stale{")
        if random.below(3) > 0 { try editSomething(on: first, choice: random.below(4), runsAway: false) } else { try sync(first) }
        probeCopyDrive(view, drive)
        log.append("restore")
        if random.below(2) == 0 { try editSomething(on: second, choice: random.below(4), runsAway: false) } else { try sync(second) }
        log.append("}")
    }

    mutating func goOrComeBack(_ index: Int) throws {
        if offline.contains(index) {
            offline.remove(index)
            macs[index].use(drive: drive)
            log.append("\(Self.name(index))back")
            try sync(index)
        } else {
            offline.insert(index)
            macs[index].use(drive: nowhere)
            log.append("\(Self.name(index))offline")
        }
    }

    mutating func step() throws {
        let index = random.below(macs.count)
        switch random.below(20) {
        case 0...9: try editSomething(on: index, choice: random.below(4), runsAway: random.below(4) == 0)
        case 10...13: try sync(index)
        case 14...16: try staleView()
        default: try goOrComeBack(index)
        }
    }

    mutating func settle() throws {
        for index in offline.sorted() {
            macs[index].use(drive: drive)
            log.append("\(Self.name(index))back")
        }
        offline = []
        for _ in 0..<(macs.count + 3) {
            var quiet = true
            for index in random.shuffled(Array(macs.indices)) {
                let outcome = try run(index, at: nextMinute())
                log.append("\(Self.name(index))settle\(outcome.uploaded ? "^" : "")")
                if outcome.uploaded || outcome.changed { quiet = false }
            }
            if quiet { break }
        }
    }

    mutating func result() throws -> HistoryResult {
        var out = HistoryResult()
        for index in macs.indices where try run(index, at: nextMinute()).uploaded { out.uploading = true }
        let lists = macs.map { list.items($0.config) }
        for (item, want) in expected.sorted(by: { $0.key < $1.key }) {
            if olderIndex != nil {
                if !want.everRemoved, want.reachedANewerMac, lists.contains(where: { !$0.contains(item) }) { out.lost.append(item) }
            } else if want.present {
                if lists.contains(where: { !$0.contains(item) }) { out.lost.append(item) }
                if kind.isCommands, macs.contains(where: { prompt(item, on: $0).map { $0 != want.prompt } ?? false }) {
                    out.version.append(item)
                }
            } else if lists.contains(where: { $0.contains(item) }) {
                out.back.append(item)
            }
        }
        out.differ = lists.contains { $0 != lists[0] }
        let held = lists.enumerated().map { "\(Self.name($0.offset))=\($0.element)" }.joined(separator: " ")
        let prompts = kind.isCommands
            ? macs.enumerated().map { index, mac in
                "\(Self.name(index)): \(mac.config.customCommands.map { "\($0.name):\($0.prompt ?? "-")" })"
            }.joined(separator: " ")
            : ""
        out.story = "seed \(seed), \(list.key): lost \(out.lost), back \(out.back), wrong version \(out.version), "
            + "differ \(out.differ), uploading \(out.uploading)\n\(held)\n\(prompts)\n\(log.joined(separator: " "))"
        return out
    }
}

@Suite
struct SyncRandomHistoryAcceptanceTests {
    static let historiesPerBatch = Int(ProcessInfo.processInfo.environment["SYNC_HISTORIES"] ?? "") ?? 6
    static let steps = 22

    private static func play(_ seed: Int, _ macCount: Int, withOlderMac: Bool = false, steps: Int = Self.steps) throws -> HistoryResult {
        var history = try History(seed: seed, macCount: macCount, withOlderMac: withOlderMac)
        try #require(history.isReady, "setup: seed \(seed), \(history.list.key)")
        for _ in 0..<steps { try history.step() }
        try history.settle()
        return try history.result()
    }

    @Test(arguments: [1, 2, 3], 0..<10)
    func withOneMacOn078NoItemThatNobodyRemovedIsLostAndTheMacsAgree(_ newerCount: Int, _ batch: Int) throws {
        let first = batch * Self.historiesPerBatch + 1
        var failures: [Int] = [], shortest: (steps: Int, story: String)?
        for seed in first..<(first + Self.historiesPerBatch) where try Self.play(seed, newerCount, withOlderMac: true).failed {
            failures.append(seed)
            for steps in 0...Self.steps where steps < shortest?.steps ?? .max {
                let result = try Self.play(seed, newerCount, withOlderMac: true, steps: steps)
                if result.failed { shortest = (steps, result.story) }
            }
        }
        #expect(failures.isEmpty, Comment(rawValue: "\(newerCount) newer Macs and one on 0.7.8 (the last), seeds \(failures) fail, "
            + "the shortest after \(shortest?.steps ?? 0) steps: \(shortest?.story ?? "")"))
    }

    @Test(arguments: [2, 3, 4], 0..<10)
    func randomHistoriesEndWithTheLatestEventOfEveryItemOnEveryMac(_ macCount: Int, _ batch: Int) throws {
        let first = batch * Self.historiesPerBatch + 1
        let seeds = first..<(first + Self.historiesPerBatch)
        var results: [HistoryResult] = []
        for seed in seeds {
            results.append(try Self.play(seed, macCount))
        }
        let lost = results.filter { !$0.lost.isEmpty }.count
        let back = results.filter { !$0.back.isEmpty }.count
        let version = results.filter { !$0.version.isEmpty }.count
        let differ = results.filter(\.differ).count
        let uploading = results.filter(\.uploading).count
        print("SYNC-HISTORIES macs=\(macCount) histories=\(results.count) lost=\(lost) back=\(back) "
              + "version=\(version) differ=\(differ) uploading=\(uploading)")
        let firstFailure = results.first(where: \.failed)?.story ?? ""
        #expect(firstFailure.isEmpty, Comment(rawValue:
            "\(macCount) Macs, seeds \(seeds.lowerBound)-\(seeds.upperBound - 1): lost in \(lost), removed back in \(back), "
            + "versions wrong in \(version), lists differ in \(differ), still uploading in \(uploading)\n\(firstFailure)"))
    }
}

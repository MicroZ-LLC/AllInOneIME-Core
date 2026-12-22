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
    let macs: [ProbeMac]
    var random: HistoryRandom
    var offline: Set<Int> = []
    var expected: [String: Expected] = [:]
    var minute = 10.0
    var counter = 0
    var snapshots = 0
    var log: [String] = []

    var list: SyncedListKey { kind.list }

    init(seed: Int, macCount: Int) {
        self.seed = seed
        kind = HistoryList.rotation[(seed - 1) % HistoryList.rotation.count]
        random = HistoryRandom(state: UInt64(seed) &* 7919 &+ UInt64(macCount) &* 104_729)
        drive = world.drive("history")
        let list = kind.list
        var made: [ProbeMac] = []
        for index in 0..<macCount {
            made.append(ProbeMac(Self.name(index), in: world, drive: drive) { config in
                list.prepare(&config)
                guard index == 0 else { return }
                for item in list.start where !list.items(config).contains(item) { list.add(&config, item) }
            })
        }
        macs = made
        for round in 0..<2 {
            for (index, mac) in macs.enumerated() { mac.sync(at: pt(Double(1 + round * 4) + Double(index) * 0.5)) }
        }
        for item in list.start { expected[item] = Expected(present: true, prompt: "do " + item) }
    }

    static func name(_ index: Int) -> String { String(UnicodeScalar(UInt8(65 + index))) }

    var isReady: Bool { macs.allSatisfy { Set(list.items($0.config)) == Set(list.start) } }

    func prompt(_ item: String, on mac: ProbeMac) -> String? { mac.config.customCommands.first { $0.name == item }?.prompt }

    mutating func nextMinute() -> Double {
        minute += 1
        return minute
    }

    mutating func change(_ index: Int, runsAway: Bool, _ apply: (inout Config) -> Void) {
        let mac = macs[index], at = nextMinute()
        mac.edit(at: pt(at)) { config in
            apply(&config)
            if let first = config.outputLanguages.first { config.outputLanguage = first }
            if let first = config.inputLanguages.first { config.defaultInput = first }
        }
        if runsAway && !offline.contains(index) {
            mac.use(drive: nowhere)
            mac.sync(at: pt(at + 0.25))
            mac.use(drive: drive)
            log.append("run-away")
        } else {
            mac.sync(at: pt(at + 0.25))
        }
    }

    var nowhere: URL { world.root.appendingPathComponent("nowhere/drive") }

    mutating func add(_ item: String, on index: Int, runsAway: Bool) {
        counter += 1
        let prompt = "version \(counter) of " + item
        let list = list, isCommands = kind.isCommands
        log.append("@\(Int(minute) + 1) \(Self.name(index))+\(item)")
        expected[item] = Expected(present: true, prompt: prompt)
        change(index, runsAway: runsAway) { config in
            list.add(&config, item)
            if isCommands, let i = config.customCommands.firstIndex(where: { $0.name == item }) {
                config.customCommands[i].prompt = prompt
            }
        }
    }

    mutating func editSomething(on index: Int, choice: Int, runsAway: Bool) {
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
            expected[item] = Expected(present: true, prompt: prompt)
            change(index, runsAway: runsAway) { config in
                if let i = config.customCommands.firstIndex(where: { $0.name == item }) { config.customCommands[i].prompt = prompt }
            }
        } else if choice == 1 || choice == 2, !removable.isEmpty {
            let item = random.pick(removable)
            let list = list
            log.append("@\(Int(minute) + 1) \(Self.name(index))-\(item)")
            expected[item]?.present = false
            change(index, runsAway: runsAway) { list.remove(&$0, item) }
        } else if choice == 3, !gone.isEmpty {
            add(random.pick(gone), on: index, runsAway: runsAway)
        } else {
            counter += 1
            let used = Set(expected.keys).union(shown)
            if let item = kind.unused(used, counter: seed * 100 + counter) {
                add(item, on: index, runsAway: runsAway)
            } else if !gone.isEmpty {
                add(random.pick(gone), on: index, runsAway: runsAway)
            }
        }
    }

    mutating func sync(_ index: Int) {
        let at = nextMinute()
        macs[index].sync(at: pt(at))
        log.append("@\(Int(at)) \(Self.name(index))sync" + (offline.contains(index) ? "(offline)" : ""))
    }

    mutating func staleView() {
        let online = macs.indices.filter { !offline.contains($0) }
        guard online.count >= 2 else { return sync(random.below(macs.count)) }
        let pair = random.shuffled(online)
        let (first, second) = (pair[0], pair[1])
        snapshots += 1
        let view = world.root.appendingPathComponent("view-\(snapshots)")
        probeCopyDrive(drive, view)
        log.append("stale{")
        if random.below(3) > 0 { editSomething(on: first, choice: random.below(4), runsAway: false) } else { sync(first) }
        probeCopyDrive(view, drive)
        log.append("restore")
        if random.below(2) == 0 { editSomething(on: second, choice: random.below(4), runsAway: false) } else { sync(second) }
        log.append("}")
    }

    mutating func goOrComeBack(_ index: Int) {
        if offline.contains(index) {
            offline.remove(index)
            macs[index].use(drive: drive)
            log.append("\(Self.name(index))back")
            sync(index)
        } else {
            offline.insert(index)
            macs[index].use(drive: nowhere)
            log.append("\(Self.name(index))offline")
        }
    }

    mutating func step() {
        let index = random.below(macs.count)
        switch random.below(20) {
        case 0...9: editSomething(on: index, choice: random.below(4), runsAway: random.below(4) == 0)
        case 10...13: sync(index)
        case 14...16: staleView()
        default: goOrComeBack(index)
        }
    }

    mutating func settle() {
        for index in offline.sorted() {
            macs[index].use(drive: drive)
            log.append("\(Self.name(index))back")
        }
        offline = []
        for _ in 0..<(macs.count + 3) {
            var quiet = true
            for index in random.shuffled(Array(macs.indices)) {
                let report = macs[index].sync(at: pt(nextMinute()))
                log.append("\(Self.name(index))settle\(report.uploaded.isEmpty ? "" : "^")")
                if !report.uploaded.isEmpty || !report.applied.isEmpty { quiet = false }
            }
            if quiet { break }
        }
    }

    mutating func result() -> HistoryResult {
        var out = HistoryResult()
        let last = macs.indices.map { macs[$0].sync(at: pt(nextMinute())) }
        out.uploading = last.contains { !$0.uploaded.isEmpty }
        let lists = macs.map { list.items($0.config) }
        for (item, want) in expected.sorted(by: { $0.key < $1.key }) {
            if want.present {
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
            ? macs.map { mac in "\(mac.name): \(mac.config.customCommands.map { "\($0.name):\($0.prompt ?? "-")" })" }.joined(separator: " ")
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

    @Test(arguments: [2, 3, 4], 0..<10)
    func randomHistoriesEndWithTheLatestEventOfEveryItemOnEveryMac(_ macCount: Int, _ batch: Int) throws {
        let first = batch * Self.historiesPerBatch + 1
        let seeds = first..<(first + Self.historiesPerBatch)
        var results: [HistoryResult] = []
        for seed in seeds {
            var history = History(seed: seed, macCount: macCount)
            try #require(history.isReady, "setup: seed \(seed), \(history.list.key)")
            for _ in 0..<Self.steps { history.step() }
            history.settle()
            results.append(history.result())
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

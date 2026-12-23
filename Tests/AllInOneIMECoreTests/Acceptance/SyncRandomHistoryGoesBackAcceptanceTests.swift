import AllInOneIMETestSupport
import Foundation
import Testing
@testable import AllInOneIMECore

private struct BackHistory {
    static let stepsBefore = 6, steps = 16

    var history: History
    let startsOn078: Bool
    var uploads: [Data] = []
    var undone: [String] = []

    init(seed: Int, macCount: Int, withOlderMac: Bool, startsOn078: Bool) throws {
        history = try History(seed: seed, macCount: macCount - (withOlderMac ? 1 : 0), withOlderMac: withOlderMac)
        self.startsOn078 = startsOn078
        try #require(history.isReady, "setup: seed \(seed), \(history.list.key)")
    }

    private var url: URL { SyncDriveText.settingsURL(history.drive) }

    private func asOn078() throws {
        for case let mac as ProbeMac in history.macs {
            var state = try SyncedPair.object(at: mac.engine.stateURL).filter { SyncedPair.previousStateFields.contains($0.key) }
            if case let .object(entries)? = state["entries"] { state["entries"] = .object(SyncedPair.previousEntries(entries)) }
            try SyncedPair.write(state, to: mac.engine.stateURL)
        }
        try SyncedPair.write(SyncedPair.previousEntries(try SyncedPair.object(at: url)), to: url)
    }

    private func minute(_ value: AIConfig.JSONValue?) -> String {
        if case let .object(stamp)? = value { return minute(stamp["modified"]) }
        guard case let .string(text)? = value, let date = ICloudSync.date(text) else { return "nothing" }
        return "@" + String(format: "%.2f", date.timeIntervalSince(pt(0)) / 60)
    }

    private mutating func goBack() throws {
        let macs = history.macs, list = history.list
        let online = macs.indices.filter { !history.offline.contains($0) }
        let before = macs.map(\.config)
        let shared = list.items(before[0]).filter { item in before.allSatisfy { list.items($0).contains(item) } }
        let prompts = shared.map { item in Set(macs.map { history.prompt(item, on: $0) }) }
        try history.random.pick(uploads.dropLast()).write(to: url, options: .atomic)
        let upload = SyncDriveText.entry(list.key, in: history.drive) ?? [:]
        history.log.append("@\(Int(history.minute)) iCloud goes back to \(upload["removals"] == nil ? "a 0.7.8 upload" : "an upload") "
            + "of \(minute(upload["modified"])), based on \(minute(upload["base"])){")
        for _ in 0..<3 { for index in history.random.shuffled(online) { try history.sync(index) } }
        history.log.append("}")
        for (item, versions) in zip(shared, prompts) {
            let kept = online.allSatisfy { list.items(macs[$0].config).contains(item) }
            let same = !history.kind.isCommands || versions.count > 1
                || online.allSatisfy { versions.contains(history.prompt(item, on: macs[$0])) }
            if !kept || !same { undone.append("\(item) \(kept ? "reverted" : "lost") @\(Int(history.minute))") }
        }
    }

    mutating func play() throws -> String? {
        for step in 0..<Self.steps {
            let isBefore = step < Self.stepsBefore
            if startsOn078, isBefore { try asOn078() }
            let file = try Data(contentsOf: url)
            if uploads.last != file { uploads = uploads.suffix(4) + [file] }
            if !isBefore, uploads.count > 1, history.random.below(3) == 0 { try goBack() } else { try history.step() }
        }
        try history.settle()
        let result = try history.result()
        let failed = startsOn078 ? result.differ || result.uploading : result.failed
        return failed || !undone.isEmpty ? "undone when iCloud went back: \(undone), \(result.story)" : nil
    }
}

@Suite
struct SyncRandomHistoryGoesBackAcceptanceTests {
    @Test(arguments: [(2, false), (3, false), (2, true), (3, true)], [false, true])
    func nothingIsUndoneWhenICloudGoesBackToOneOfTheLastUploads(_ macs: (count: Int, withOlderMac: Bool), _ startsOn078: Bool) throws {
        let seeds = SyncCases.seeds.map { Array(1...$0) } ?? (startsOn078 && !macs.withOlderMac ? Array(1...8) : [1, 2, 3, 4].map { $0 * 2 - macs.count % 2 })
        let failures = try seeds.compactMap { seed in
            var history = try BackHistory(seed: seed, macCount: macs.count, withOlderMac: macs.withOlderMac, startsOn078: startsOn078)
            return try history.play()
        }
        #expect(failures.isEmpty, Comment(rawValue: "\(macs.count) Macs\(macs.withOlderMac ? ", the last on 0.7.8" : "")"
            + "\(startsOn078 ? ", all updated from 0.7.8 on the way" : ""): \(failures.count) of \(seeds.count) fail\n" + failures.joined(separator: "\n\n")))
    }
}

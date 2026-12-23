import Foundation
@testable import AllInOneIMECore

struct JargonText {
    struct Line: Equatable { var text: String, end: String }

    var lines: [Line]

    init(_ data: Data) {
        lines = []
        var rest = data[...]
        while !rest.isEmpty {
            let end = rest.firstIndex(of: 0x0A).map { $0 + 1 } ?? rest.endIndex
            var line = String(decoding: rest[..<end], as: UTF8.self).unicodeScalars, tail = ""
            for ending: Unicode.Scalar in ["\n", "\r"] where line.last == ending {
                line.removeLast()
                tail = String(ending) + tail
            }
            lines.append(Line(text: String(line), end: tail))
            rest = rest[end...]
        }
    }

    var data: Data { Data(lines.map { $0.text + $0.end }.joined().utf8) }
    var items: [String] { lines.map { $0.text.trimmingCharacters(in: .whitespaces) }.filter { !$0.isEmpty } }

    private var end: String { lines.contains { $0.end == "\r\n" } ? "\r\n" : "\n" }

    mutating func insert(_ text: String, at index: Int) {
        let end = end
        if index == lines.count, index > 0, lines[index - 1].end.isEmpty { lines[index - 1].end = end }
        lines.insert(Line(text: text, end: end), at: index)
    }

    mutating func remove(_ item: String) { lines.removeAll { $0.text.trimmingCharacters(in: .whitespaces) == item } }

    mutating func change(_ item: String, to text: String) {
        for index in lines.indices where lines[index].text.trimmingCharacters(in: .whitespaces) == item { lines[index].text = text }
    }

    mutating func switchLineEnds() {
        let new = end == "\n" ? "\r\n" : "\n"
        for index in lines.indices where !lines[index].end.isEmpty { lines[index].end = new }
    }

    mutating func removeLastLineEnd() { if !lines.isEmpty { lines[lines.count - 1].end = "" } }
}

final class JargonPlayer {
    enum Kind { case newer(ProbeMac), older(OlderJargonMac078) }

    let name: String
    let kind: Kind
    let side: JargonCloudSide
    let clock: Double
    var isUnfinished = false
    private(set) var hasSynced = false
    var isOff = false

    init(_ name: String, older: Bool, clock: Double, in world: ProbeWorld) {
        self.name = name
        self.clock = clock
        side = JargonCloudSide(drive: world.drive("history-" + name))
        let mac = ProbeMac.withJargonCrashes("history-" + name, in: world, drive: side.drive)
        kind = older
            ? .older(OlderJargonMac078(id: "0.7.8-" + name, file: mac.dir.appendingPathComponent("jargon.txt"), folder: mac.engine.folder))
            : .newer(mac)
    }

    var isOlder: Bool { if case .older = kind { true } else { false } }

    var id: String {
        switch kind {
        case let .newer(mac): mac.state.macID
        case let .older(mac): mac.id
        }
    }

    var record: ICloudSync.Entry? {
        switch kind {
        case let .newer(mac): mac.state.entries[ICloudSync.jargonKey]
        case let .older(mac): mac.record
        }
    }

    var file: URL {
        switch kind {
        case let .newer(mac): mac.dir.appendingPathComponent("jargon.txt")
        case let .older(mac): mac.file
        }
    }

    var bytes: Data { (try? Data(contentsOf: file)) ?? Data() }
    var text: JargonText { JargonText(bytes) }

    func date(_ minute: Double) -> Date { pt(minute + clock) }

    func save(_ text: JargonText, at minute: Double) {
        try! text.data.write(to: file)
        probeTouch(file, date(minute))
    }

    func turn(on: Bool, byCategory: Bool, at minute: Double) {
        isOff = !on
        switch kind {
        case let .older(mac): mac.isOn = on
        case let .newer(mac):
            mac.edit(at: date(minute)) {
                if on { ($0.iCloudSync.enabled, $0.iCloudSync.jargon) = (true, true) } else if byCategory { $0.iCloudSync.jargon = false } else { $0.iCloudSync.enabled = false }
            }
        }
    }

    @discardableResult
    func run(at minute: Double, during: (() -> Void)? = nil) throws -> Bool {
        var moved = false
        try side.noteWrites(at: minute) {
            switch kind {
            case let .older(mac):
                let outcome = try mac.run(at: date(minute))
                moved = outcome.uploaded || outcome.changed || outcome.waiting
                hasSynced = !outcome.waiting
            case let .newer(mac):
                var engine = mac.engine
                engine.now = { self.date(minute) }
                if let during { engine.afterQuestionsRead = during }
                let report = engine.run()
                moved = !report.uploaded.isEmpty || report.jargonChanged || ![.synced, .off].contains(report.outcome)
                hasSynced = report.outcome == .synced
            }
        }
        return moved
    }

    func runStopped(_ crash: JargonCrash, at minute: Double) {
        guard case let .newer(mac) = kind else { return }
        side.noteWrites(at: minute) { _ = mac.syncStopped(crash, at: date(minute)) }
    }
}

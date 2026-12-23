import Foundation

extension OneAt {
    static func rowsByWords(_ text: String, _ input: Input) -> (early: [Action], exact: [Action]) {
        let commands = found(byWords: text, input).filter { !input.noAI || !$0.usesAI }.map(Action.command)
        let exact = input.inserts.filter(\.strong).map(Action.insert)
        return exact.isEmpty ? (commands, []) : ([], exact + commands)
    }

    static func arranged(_ rows: [Action], files: [SearchResult].SubSequence, _ input: Input) -> [Action] {
        let asking = withAskFront(withFiles(rows, files.map(Action.open)), front: input.front, pointed: input.pointed)
        return pinningSettings(withWeakInserts(asking, input.inserts), input)
    }

    static func withAskFront(_ rows: [Action], front: Bool, pointed: Bool) -> [Action] {
        guard front, let ask = rows.firstIndex(of: .write(.question)) else { return rows }
        var rows = rows
        guard pointed else {
            rows.insert(.askFront, at: ask + 1)
            return rows
        }
        rows.remove(at: ask)
        return [.askFront, .write(.question)] + rows
    }

    static func askRows(pointed: Bool) -> [Action] {
        pointed ? [.askFront, .write(.question)] : [.write(.question), .askFront]
    }

    static func withFiles(_ rows: [Action], _ files: [Action]) -> [Action] {
        let files = files.filter { !rows.contains($0) }
        guard !rows.isEmpty, !files.isEmpty else { return rows }
        let ask = rows.count > 1 && rows.last == .write(.question) ? 1 : 0
        return Array(rows.dropLast(ask)) + files + rows.suffix(ask)
    }

    static func withWeakInserts(_ rows: [Action], _ inserts: [OneAtInsert]) -> [Action] {
        guard let ask = rows.lastIndex(where: { $0 == .write(.question) || $0 == .askFront }) else { return rows }
        var rows = rows
        rows.insert(contentsOf: inserts.filter { !$0.strong }.map(Action.insert), at: ask + 1)
        return rows
    }
}

import AllInOneIMECore
import Foundation

struct FieldStanding: Equatable {
    static let comparedUnits = 200

    var before: String
    var after: String?
    var selection: Range<Int>?
    var selects = false

    init(before: String, after: String?) { (self.before, self.after) = (before, after) }

    init(_ context: WireContext) {
        (before, after, selection) = (context.before, context.after, context.selection)
        selects = !context.selText.isEmpty
    }

    func typed(_ text: String) -> FieldStanding { FieldStanding(before: before + text, after: after) }

    func isSame(as other: FieldStanding) -> Bool {
        if let selection, let now = other.selection, selection != now { return false }
        let (one, two) = (Self.plain(before), Self.plain(other.before))
        let shorter = min(one.utf16.count, two.utf16.count)
        guard one == two || shorter >= Self.comparedUnits && (one.hasSuffix(two) || two.hasSuffix(one)) else { return false }
        guard let after, let now = other.after else { return true }
        return Self.restOfLine(after) == Self.restOfLine(now)
    }

    func endsIn(_ token: String) -> Bool {
        !selects && (token.isEmpty || before.hasSuffix(token) || before.isEmpty && after == nil)
    }

    private static func plain(_ text: String) -> String {
        text.replacingOccurrences(of: "\r\n", with: "\n").replacingOccurrences(of: "\r", with: "\n")
            .replacingOccurrences(of: "\u{A0}", with: " ")
    }

    private static func restOfLine(_ after: String) -> String { String(plain(after).prefix { $0 != "\n" }) }
}

struct GhostShowing {
    enum Source { case key, later, confirmed }
    enum Place { case here, notYet, elsewhere }

    static let looks: [TimeInterval] = [0.015, 0.02, 0.03, 0.05, 0.08, 0.12]

    var text: String?
    var offers = false
    var up = false
    var looked = 0
    var turn = 0
    var source = Source.later
    var moved = false
    private var place: FieldStanding?
    private var earlier: FieldStanding?
    private var lastBefore: String?

    var isWaiting: Bool { text != nil && !up }

    mutating func left() {
        turn += 1
        (place, earlier, lastBefore, moved) = (nil, nil, nil, false)
    }

    mutating func stands(at field: FieldStanding) { (place, earlier) = (field, nil) }

    mutating func keyComes(in field: FieldStanding?, token: String) {
        (turn, looked) = (turn + 1, 0)
        guard let field else { return left() }
        let tokenLeft = !field.endsIn(token) && lastBefore != field.before
        moved = field.selects || tokenLeft || place.map { !$0.isSame(as: field) } ?? false
        (earlier, place, lastBefore) = (field, nil, field.before)
    }

    mutating func keyCame(inserting text: String, escapes: Bool) {
        moved = false
        if !text.isEmpty { place = earlier.map { $0.typed(text) } } else if escapes { place = earlier }
    }

    func place(in field: FieldStanding) -> Place {
        guard let place, !field.selects else { return .elsewhere }
        if place.isSame(as: field) { return .here }
        return earlier?.isSame(as: field) ?? false ? .notYet : .elsewhere
    }
}

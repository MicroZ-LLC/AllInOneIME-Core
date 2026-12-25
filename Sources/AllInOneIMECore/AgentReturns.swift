import Foundation

public struct AgentPlace: Equatable, Sendable {
    public let app: String
    public let place: FieldPlace
    public var pane: AgentPane

    public init?(app: String?, place: FieldPlace?, pane: AgentPane = .chat) {
        guard let app, let place, FieldPlace.chatAppsWhoseFieldNamesTheChat.contains(app.lowercased()),
              FieldPlace.tellsConversationsApart(place, app: app) else { return nil }
        self.app = app
        self.place = place
        self.pane = pane
    }

    static let request = """
        This was asked from the message box of a chat. Your last message is put in that box as a draft, for the person \
        to read and send themselves; you never send it. So make your last message the text of that chat message and \
        nothing else: plain text, in the language of the chat, with no introduction and no remarks about it.
        """

    public static func asked(_ prompt: String) -> String { prompt + "\n\n" + request }

    public static func question(in prompt: String) -> String {
        prompt.hasSuffix("\n\n" + request) ? String(prompt.dropLast(request.count + 2)) : prompt
    }

    static var started: String { tr("已交给 Claude，做完会放回这个输入框", "Claude is on it; the result comes back to this box") }

    func holds(_ field: AgentField) -> Bool { isSame(app: field.app, place: field.place, pane: field.pane) }

    func isSame(as other: AgentPlace) -> Bool { isSame(app: other.app, place: other.place, pane: other.pane) }

    private func isSame(app other: String, place now: FieldPlace?, pane nowPane: AgentPane) -> Bool {
        other == app && pane.isSame(as: nowPane) && isSame(as: now, in: nowPane)
    }

    public func isSame(as now: FieldPlace?, in nowPane: AgentPane = .chat) -> Bool {
        guard let now, now.label == place.label, let window = now.window.map(Self.unmarked), let asked = place.window.map(Self.unmarked)
        else { return false }
        if let workspace = nowPane.workspace, let askedWorkspace = pane.workspace, workspace != askedWorkspace { return false }
        if let chat = nowPane.chat(in: window), let askedChat = pane.chat(in: asked) { return chat == askedChat }
        return window == asked
    }

    private static func unmarked(_ window: String) -> String { window.trimmingCharacters(in: CharacterSet(charactersIn: "!*•● ")) }
}

public struct AgentField: Equatable, Sendable {
    public var app: String
    public var place: FieldPlace?
    public var pane: AgentPane
    public var text: String?
    public var secure: Bool
    public var inFront: Bool
    public var composing: Bool
    public var justUsed: Bool
    public var justTyped: Bool
    public var selected: Range<Int>?

    public init(app: String, place: FieldPlace?, pane: AgentPane = .chat, text: String?, secure: Bool = false, inFront: Bool,
                composing: Bool = false, justUsed: Bool = false, justTyped: Bool = false, selected: Range<Int>? = nil) {
        self.app = app
        self.place = place
        self.pane = pane
        self.text = text
        self.secure = secure
        self.inFront = inFront
        self.composing = composing
        self.justUsed = justUsed
        self.justTyped = justTyped
        self.selected = selected
    }

    public enum CaretMove: Equatable, Sendable { case stays, notYet, to(Int) }

    public func caretMove(sincePutIn box: AgentField) -> CaretMove {
        guard !secure, AgentPlace(app: box.app, place: box.place, pane: box.pane)?.holds(self) == true else { return .stays }
        guard let text, let selected, !isEmpty else { return .notYet }
        guard selected == 0..<0 else { return .stays }
        return .to(Self.written(in: text).utf16.count)
    }

    public static func isEmpty(_ text: String) -> Bool {
        text.unicodeScalars.allSatisfy { CharacterSet.newlines.contains($0) || $0.properties.isDefaultIgnorableCodePoint }
    }

    private static func written(in text: String) -> String {
        String(text.reversed().drop { isEmpty(String($0)) }.reversed())
    }

    var isEmpty: Bool { text.map(Self.isEmpty) ?? false }
    var isInUse: Bool { justUsed || justTyped }

    public func holds(_ result: String) -> Bool {
        guard !secure, let text else { return false }
        return Self.lines(text) == Self.lines(result)
    }

    private static func lines(_ text: String) -> [[String]] {
        visible(text).split(whereSeparator: \.isNewline)
            .map { withoutListMark($0).split(whereSeparator: \.isWhitespace).map(String.init) }.filter { !$0.isEmpty }
    }

    private static func visible(_ text: String) -> String {
        String(String.UnicodeScalarView(text.unicodeScalars.filter { !$0.properties.isDefaultIgnorableCodePoint }))
    }

    private static func withoutListMark(_ line: Substring) -> Substring {
        let line = line.drop(while: \.isWhitespace)
        let number = line.prefix(while: \.isNumber)
        let mark = number.isEmpty ? line.prefix { "-*•◦▪".contains($0) } : line.dropFirst(number.count).prefix { ".)".contains($0) }
        let rest = line.dropFirst(number.count + mark.count)
        return mark.count == 1 && rest.first?.isWhitespace == true ? rest : line
    }
}

public struct AgentReturns: Sendable {
    public struct Draft: Equatable, Sendable {
        public let id: String
        public let text: String
    }

    static let life: TimeInterval = 24 * 3600
    static let longestStart: TimeInterval = 120
    static let longest = 4000

    private struct Putting: Equatable {
        let text: String
        let seen: Bool
        let again: Bool
        var usedSince = false

        var mayBeRepeated: Bool { !seen && !again && !usedSince }
    }

    private enum Stage: Equatable { case asked, working, ready(String), put(Putting) }

    private struct Entry {
        var id: String
        var place: AgentPlace
        let since: Date
        var stage = Stage.working
        var emptyWhenLeft = false
        var wasRefused = false

        var unseen: String? {
            switch stage {
            case let .ready(text): return text
            case let .put(put) where !put.seen: return put.text
            default: return nil
            }
        }

        var life: TimeInterval { stage == .asked ? AgentReturns.longestStart : AgentReturns.life }
    }

    private var entries: [Entry] = []
    private var givenUp: [Draft] = []

    public init() {}

    public var isEmpty: Bool { entries.isEmpty }
    public var apps: Set<String> { Set(entries.map(\.place.app)) }
    public var ids: Set<String> { Set(entries.map(\.id)) }

    public mutating func asked(_ token: String, at place: AgentPlace, now: Date) {
        entries.append(Entry(id: token, place: place, since: now, stage: .asked))
    }

    public mutating func began(_ id: String, asked token: String? = nil, at place: AgentPlace, now: Date) {
        var entry = Entry(id: id, place: place, since: now)
        if let index = entries.firstIndex(where: { $0.id == token && $0.stage == .asked }) {
            let asked = entries.remove(at: index)
            (entry.place, entry.emptyWhenLeft) = (asked.place, asked.emptyWhenLeft)
        } else if token != nil {
            entry.place.pane = .unknown
        }
        entries.append(entry)
    }

    public mutating func found(_ id: String, in pane: AgentPane) {
        for index in entries.indices where entries[index].id == id { entries[index].place.pane = pane }
    }

    public mutating func ended(_ id: String, reply: String?, succeeded: Bool) -> Bool {
        guard let index = entries.firstIndex(where: { $0.id == id }) else { return false }
        guard entries[index].stage == .working else { return true }
        let text = reply?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        guard succeeded, !text.isEmpty, text.count <= Self.longest, entries[index].place.pane.kind != .unknown else {
            entries.remove(at: index)
            return false
        }
        var entry = entries.remove(at: index)
        entry.stage = .ready(text)
        entries.append(entry)
        return true
    }

    public mutating func expire(now: Date) {
        for entry in entries where now.timeIntervalSince(entry.since) > entry.life { giveUp(entry) }
        entries.removeAll { now.timeIntervalSince($0.since) > $0.life }
    }

    private mutating func giveUp(_ entry: Entry) {
        if let text = entry.unseen { givenUp.append(Draft(id: entry.id, text: text)) }
    }

    public mutating func takeGivenUp() -> [Draft] {
        defer { givenUp = [] }
        return givenUp
    }

    public func isPut(_ id: String) -> Bool {
        guard let entry = entries.first(where: { $0.id == id }), case let .put(put) = entry.stage else { return false }
        return put.seen
    }

    public func isWaiting(in app: String) -> Bool { entries.contains { $0.place.app == app && $0.unseen != nil } }

    public func wasEmptyWhenLeft(_ id: String) -> Bool { entries.first { $0.id == id }?.emptyWhenLeft ?? false }

    private func here(_ field: AgentField) -> [Int] {
        entries.indices.filter { entries[$0].place.holds(field) }
    }

    public mutating func sawInFront(_ field: AgentField) {
        guard !field.secure, field.text != nil, !(field.isEmpty && field.justTyped) else { return }
        for index in here(field) { entries[index].emptyWhenLeft = field.isEmpty && !field.composing }
    }

    public mutating func left(_ field: AgentField) {
        guard !field.isEmpty else { return }
        for index in here(field) { entries[index].emptyWhenLeft = false }
    }

    public mutating func typed(in app: String) {
        for index in entries.indices where entries[index].place.app == app { entries[index].emptyWhenLeft = false }
        used(app)
    }

    public mutating func used(_ app: String) {
        for index in entries.indices where entries[index].place.app == app {
            guard case var .put(put) = entries[index].stage else { continue }
            put.usedSince = true
            entries[index].stage = .put(put)
        }
    }

    public mutating func draft(for field: AgentField) -> Draft? {
        if field.inFront { sawInFront(field) }
        guard !field.secure, !field.composing, field.text != nil else { return nil }
        let here = here(field)
        if let index = here.first(where: { isTaken(entries[$0], by: field) }) { return checked(index, in: field) }
        guard field.isEmpty, !field.isInUse, let index = here.first(where: { isReady(entries[$0]) }),
              entries[index].emptyWhenLeft, case let .ready(text) = entries[index].stage else { return nil }
        return Draft(id: entries[index].id, text: text)
    }

    private func isReady(_ entry: Entry) -> Bool {
        if case .ready = entry.stage { return true }
        return false
    }

    private func isTaken(_ entry: Entry, by field: AgentField) -> Bool {
        switch entry.stage {
        case .put: return true
        case let .ready(text): return entry.wasRefused && field.holds(text)
        case .asked, .working: return false
        }
    }

    private mutating func checked(_ index: Int, in field: AgentField) -> Draft? {
        saw(field)
        guard field.inFront, case let .put(put) = entries[index].stage else { return nil }
        if field.isEmpty, put.mayBeRepeated { return field.isInUse ? nil : Draft(id: entries[index].id, text: put.text) }
        giveUp(entries.remove(at: index))
        return nil
    }

    public mutating func saw(_ field: AgentField, untouchedSincePut: Bool = false) {
        for index in here(field) where isTaken(entries[index], by: field) {
            let isOurs = untouchedSincePut && field.text != nil && !field.isEmpty
            guard let text = entries[index].unseen, isOurs || field.holds(text) else { continue }
            entries[index].stage = .put(Putting(text: text, seen: true, again: false))
        }
    }

    public mutating func put(_ draft: Draft, wrote: Bool, seen: Bool = true) {
        guard let index = entries.firstIndex(where: { $0.id == draft.id }) else { return }
        var again = false
        if case .put = entries[index].stage { again = true }
        guard wrote || again else {
            entries[index].wasRefused = true
            return
        }
        entries[index].stage = .put(Putting(text: draft.text, seen: wrote && seen, again: again))
        for other in entries.indices where other != index && entries[other].place.isSame(as: entries[index].place) {
            entries[other].emptyWhenLeft = false
        }
    }
}

extension AgentSession {
    public var succeeded: Bool { progress == .done && !isCutShort }
}

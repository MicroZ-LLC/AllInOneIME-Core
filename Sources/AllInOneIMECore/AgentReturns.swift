import Foundation

public struct AgentPlace: Equatable, Sendable {
    public let app: String
    public let place: FieldPlace

    public init?(app: String?, place: FieldPlace?) {
        guard let app, let place, FieldPlace.chatAppsWhoseFieldNamesTheChat.contains(app.lowercased()),
              FieldPlace.tellsConversationsApart(place, app: app) else { return nil }
        self.app = app
        self.place = place
    }

    static let request = """
        This was asked from the message box of a chat. Your last message is put in that box as a draft, for the person \
        to read and send themselves; you never send it. So make your last message the text of that chat message and \
        nothing else: plain text, in the language of the chat, with no introduction and no remarks about it.
        """

    public static func asked(_ prompt: String) -> String { prompt + "\n\n" + request }

    static var started: String { tr("已交给 Claude，做完会放回这个输入框", "Claude is on it; the result comes back to this box") }

    public func isSame(as now: FieldPlace?) -> Bool {
        guard let now, now.label == place.label, let window = now.window, let asked = place.window else { return false }
        return Self.chat(window) == Self.chat(asked)
    }

    private static func chat(_ window: String) -> [String] {
        let marks = CharacterSet(charactersIn: "!*•● ")
        return window.trimmingCharacters(in: marks).components(separatedBy: " - ").enumerated().filter { index, part in
            index < 2 || part.first?.isNumber != true
        }.map(\.element)
    }
}

public struct AgentField: Equatable, Sendable {
    public var app: String
    public var place: FieldPlace?
    public var text: String?
    public var secure: Bool
    public var inFront: Bool
    public var composing: Bool
    public var selected: Range<Int>?

    public init(app: String, place: FieldPlace?, text: String?, secure: Bool = false, inFront: Bool, composing: Bool = false,
                selected: Range<Int>? = nil) {
        self.app = app
        self.place = place
        self.text = text
        self.secure = secure
        self.inFront = inFront
        self.composing = composing
        self.selected = selected
    }

    public enum CaretMove: Equatable, Sendable { case stays, notYet, to(Int) }

    public func caretMove(sincePutIn box: AgentField) -> CaretMove {
        guard !secure, AgentPlace(app: box.app, place: box.place)?.isSame(as: place) == true else { return .stays }
        guard let text, let selected, !isEmpty else { return .notYet }
        guard selected == 0..<0 else { return .stays }
        let unseenAtTheEnd = text.reversed().prefix { Self.isEmpty(String($0)) }
        return .to(text.utf16.count - String(unseenAtTheEnd).utf16.count)
    }

    public static func isEmpty(_ text: String) -> Bool {
        text.unicodeScalars.allSatisfy { $0.properties.isWhitespace || $0.properties.isDefaultIgnorableCodePoint }
    }

    var isEmpty: Bool { text.map(Self.isEmpty) ?? false }
}

public struct AgentReturns: Sendable {
    public struct Draft: Equatable, Sendable {
        public let id: String
        public let text: String
    }

    static let life: TimeInterval = 24 * 3600
    static let longestStart: TimeInterval = 120
    static let longest = 4000

    private enum Stage: Equatable { case asked, working, ready(String), put(String, again: Bool) }

    private struct Entry {
        var id: String
        let place: AgentPlace
        var since: Date
        var stage = Stage.working
        var emptyWhenLeft = false

        var life: TimeInterval { stage == .asked ? AgentReturns.longestStart : AgentReturns.life }
    }

    private var entries: [Entry] = []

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
            entry.emptyWhenLeft = entries.remove(at: index).emptyWhenLeft
        }
        entries.append(entry)
    }

    public mutating func ended(_ id: String, reply: String?, succeeded: Bool) -> Bool {
        guard let index = entries.firstIndex(where: { $0.id == id }) else { return false }
        let text = reply?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        guard succeeded, !text.isEmpty, text.count <= Self.longest else {
            entries.remove(at: index)
            return false
        }
        var entry = entries.remove(at: index)
        entry.stage = .ready(text)
        entries.append(entry)
        return true
    }

    public mutating func expire(now: Date) {
        entries.removeAll { now.timeIntervalSince($0.since) > $0.life }
    }

    public func isPut(_ id: String) -> Bool {
        guard let entry = entries.first(where: { $0.id == id }), case .put = entry.stage else { return false }
        return true
    }

    public func wasEmptyWhenLeft(_ id: String) -> Bool { entries.first { $0.id == id }?.emptyWhenLeft ?? false }

    private func here(_ field: AgentField) -> [Int] {
        entries.indices.filter { entries[$0].place.app == field.app && entries[$0].place.isSame(as: field.place) }
    }

    public mutating func sawInFront(_ field: AgentField) {
        guard !field.secure, field.text != nil else { return }
        for index in here(field) { entries[index].emptyWhenLeft = field.isEmpty && !field.composing }
    }

    public mutating func left(_ field: AgentField) {
        guard !field.isEmpty else { return }
        for index in here(field) { entries[index].emptyWhenLeft = false }
    }

    public mutating func typed(in app: String) {
        for index in entries.indices where entries[index].place.app == app { entries[index].emptyWhenLeft = false }
    }

    public mutating func draft(for field: AgentField) -> Draft? {
        if field.inFront { sawInFront(field) }
        guard !field.secure, !field.composing, field.text != nil else { return nil }
        let here = here(field)
        if let index = here.first(where: { if case .put = entries[$0].stage { return true } else { return false } }) {
            return checked(index, in: field)
        }
        guard field.isEmpty, let index = here.first(where: { if case .ready = entries[$0].stage { return true } else { return false } }),
              entries[index].emptyWhenLeft, case let .ready(text) = entries[index].stage else { return nil }
        return Draft(id: entries[index].id, text: text)
    }

    private mutating func checked(_ index: Int, in field: AgentField) -> Draft? {
        guard field.inFront, case let .put(text, again) = entries[index].stage else { return nil }
        if field.isEmpty, !again { return Draft(id: entries[index].id, text: text) }
        entries.remove(at: index)
        return nil
    }

    public mutating func put(_ draft: Draft, wrote: Bool) {
        guard wrote, let index = entries.firstIndex(where: { $0.id == draft.id }) else { return }
        if case .put = entries[index].stage {
            entries[index].stage = .put(draft.text, again: true)
        } else {
            entries[index].stage = .put(draft.text, again: false)
        }
        for other in entries.indices where other != index && entries[other].place == entries[index].place {
            entries[other].emptyWhenLeft = false
        }
    }
}

extension AgentSession {
    public var succeeded: Bool { ["done", "completed", "finished"].contains(state?.lowercased() ?? "") }
}

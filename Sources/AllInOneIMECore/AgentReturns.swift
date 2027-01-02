import Foundation

public struct AgentPlace: Equatable, Sendable {
    public let app: String
    public let place: FieldPlace
    public var pane: AgentPane

    public init?(app: String?, place: FieldPlace?, pane: AgentPane = .unknown) {
        guard let app, let place, Self.isMail(app) || FieldPlace.chatAppsWhoseFieldNamesTheChat.contains(app.lowercased()),
            FieldPlace.tellsConversationsApart(place, app: app)
        else { return nil }
        self.app = app
        self.place = place
        self.pane = pane
    }

    static let request = """
        This was asked from the message box of a chat. Your last message is put in that box as a draft, for the person \
        to read and send themselves; you never send it. So make your last message the text of that chat message and \
        nothing else: plain text, in the language of the chat, with no introduction and no remarks about it.
        """

    static let requestAnywhere = """
        I asked this from a text field. If I asked for text to put there, reply with only that text: plain text without \
        Markdown, at the length I asked for, with no introduction and no remarks. If you would have to guess a fact in it, \
        tell me what is missing instead. If I asked for anything else, such as an explanation or a change, answer as usual.
        """

    public static func asked(_ prompt: String) -> String { prompt + "\n\n" + request }

    func asked(_ prompt: String) -> String { isMail ? prompt + "\n\n" + Self.requestInMail : Self.asked(prompt) }

    static func askedAnywhere(_ prompt: String) -> String { prompt + "\n\n" + requestAnywhere }

    public static func question(in prompt: String) -> String {
        [request, requestInMail, requestAnywhere].first { prompt.hasSuffix("\n\n" + $0) }.map { String(prompt.dropLast($0.count + 2)) }
            ?? prompt
    }

    private static let leastOfRequestInName = 8

    static func question(inName name: String) -> String {
        var words = AgentTaskList.oneLine(name)[...]
        while let last = words.last, " ….,".contains(last) { words.removeLast() }
        let requests = [request, requestInMail, requestAnywhere].map(AgentTaskList.oneLine)
        let start = words.indices.first { index in
            let rest = words[index...].dropFirst()
            return words[index] == " " && rest.count >= leastOfRequestInName && requests.contains { $0.hasPrefix(rest) }
        }
        return start.map { String(words[..<$0]) } ?? name
    }

    static var started: String { tr("已交给 Claude，做完会放回这个输入框", "Claude is on it; the result comes back to this box") }

    var started: String { isMail ? tr("已交给 Claude，做完会放回这封邮件", "Claude is on it; the result comes back to this email") : Self.started }

    func holds(_ field: AgentField) -> Bool { isSame(app: field.app, place: field.place, pane: field.pane) }

    func isSame(as other: AgentPlace) -> Bool { isSame(app: other.app, place: other.place, pane: other.pane) }

    private func isSame(app other: String, place now: FieldPlace?, pane nowPane: AgentPane) -> Bool {
        guard other == app, pane.isSame(as: nowPane), let now else { return false }
        return now.label == place.label && FieldPlace.tellsConversationsApart(now, app: app)
    }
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
    public var justOpened: Bool
    public var selected: Range<Int>?

    public init(
        app: String, place: FieldPlace?, pane: AgentPane = .unknown, text: String?, secure: Bool = false, inFront: Bool,
        composing: Bool = false, justUsed: Bool = false, justTyped: Bool = false, justOpened: Bool = false, selected: Range<Int>? = nil
    ) {
        self.app = app
        self.place = place
        self.pane = pane
        self.text = text
        self.secure = secure
        self.inFront = inFront
        self.composing = composing
        self.justUsed = justUsed
        self.justTyped = justTyped
        self.justOpened = justOpened
        self.selected = selected
    }

    public enum CaretMove: Equatable, Sendable { case stays, notYet, to(Int) }

    public func caretMove(sincePutIn box: AgentField) -> CaretMove {
        guard !secure, AgentPlace(app: box.app, place: box.place, pane: box.pane)?.holds(self) == true else { return .stays }
        guard !AgentPlace.isMail(app) else { return isEmpty ? .notYet : .stays }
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
    var mayHoldMoreThanItTells: Bool { justOpened || justTyped || composing }
    var isInUse: Bool { justUsed || justTyped || justOpened }
    var tellsItsConversation: Bool { pane != .unknown && AgentPlace(app: app, place: place, pane: pane) != nil }

    public func holds(_ result: String) -> Bool {
        guard !secure, let text, !isEmpty else { return false }
        let (there, ours) = (AgentBoxLine.lines(of: text), AgentBoxLine.lines(of: result))
        return there.count == ours.count && zip(there, ours).allSatisfy { $0.shows($1) }
    }

    static func visible(_ text: String) -> String {
        String(String.UnicodeScalarView(text.unicodeScalars.filter { !$0.properties.isDefaultIgnorableCodePoint }))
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
    static let mostRefusals = 3

    private struct Putting: Equatable {
        let text: String
        let seen: Bool
        let again: Bool
    }

    private enum Stage: Equatable { case asked, working, ready(String), put(Putting) }

    private struct Entry {
        var id: String
        var token: String?
        var place: AgentPlace
        let since: Date
        var stage = Stage.working
        var emptyWhenLeft = false
        var refusals = 0
        var usedSinceDraft = false
        var mayBeSentSinceDraft = false
        var isOnlyTold = false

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
            (entry.token, entry.place, entry.emptyWhenLeft) = (token, asked.place, asked.emptyWhenLeft)
            entry.isOnlyTold = asked.isOnlyTold
        } else if token != nil {
            entry.place.pane = .unknown
        }
        entries.append(entry)
    }

    public mutating func found(_ asked: String, in pane: AgentPane) {
        for index in entries.indices
        where [entries[index].id, entries[index].token].contains(asked) && entries[index].place.pane == .unknown {
            entries[index].place.pane = pane
        }
    }

    public mutating func ended(_ id: String, reply: String?, succeeded: Bool) -> Bool {
        guard let index = entries.firstIndex(where: { $0.id == id }) else { return false }
        guard entries[index].stage == .working else { return true }
        let text = reply?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        guard succeeded, !AgentBoxContent.showsNoWords(text), text.count <= Self.longest, entries[index].place.pane != .unknown else {
            entries.remove(at: index)
            return false
        }
        var entry = entries.remove(at: index)
        entry.stage = .ready(text)
        entries.append(entry)
        return true
    }

    public mutating func letGo(_ id: String) { entries.removeAll { $0.id == id } }

    public mutating func expire(now: Date) {
        for entry in entries where now.timeIntervalSince(entry.since) > entry.life { giveUp(entry) }
        entries.removeAll { now.timeIntervalSince($0.since) > $0.life }
    }

    private mutating func giveUp(_ entry: Entry) {
        if let text = entry.unseen { givenUp.append(Draft(id: entry.id, text: text)) }
    }

    public mutating func giveUpIfChanged(_ mail: AgentField) {
        guard AgentPlace.isMail(mail.app), mail.text != nil, !mail.isEmpty else { return }
        for index in here(mail).reversed() where isReady(entries[index]) { giveUp(entries.remove(at: index)) }
    }

    public mutating func giveUp(_ id: String) {
        guard let index = entries.firstIndex(where: { $0.id == id }), entries[index].unseen != nil else { return }
        giveUp(entries.remove(at: index))
    }

    public mutating func onlyTell(_ asked: String) -> [String] {
        let told = entries.filter { [$0.id, $0.token].contains(asked) }.map(\.id)
        for index in entries.indices.reversed() where told.contains(entries[index].id) {
            (entries[index].place.pane, entries[index].isOnlyTold) = (.unknown, true)
            if isReady(entries[index]) { giveUp(entries.remove(at: index)) }
        }
        return told
    }

    public mutating func takeGivenUp() -> [Draft] {
        defer { givenUp = [] }
        return givenUp
    }

    public func isPut(_ id: String) -> Bool {
        guard let entry = entries.first(where: { $0.id == id }), case let .put(put) = entry.stage else { return false }
        return put.seen
    }

    public func isReady(_ id: String) -> Bool { entries.contains { $0.id == id && isReady($0) } }

    public func ids(in app: String) -> Set<String> { Set(entries.filter { $0.place.app == app }.map(\.id)) }

    public func isOnlyTold(_ id: String) -> Bool { entries.first { $0.id == id }?.isOnlyTold ?? false }

    public func isWaiting(in app: String) -> Bool { entries.contains { $0.place.app == app && $0.unseen != nil } }

    public func wasEmptyWhenLeft(_ id: String) -> Bool { entries.first { $0.id == id }?.emptyWhenLeft ?? false }

    private func here(_ field: AgentField) -> [Int] {
        entries.indices.filter { entries[$0].place.holds(field) }
    }

    public mutating func sawInFront(_ field: AgentField) {
        guard !field.mayHoldMoreThanItTells else { return isNoLongerFree(field) }
        guard !field.secure else { return }
        for index in inPane(field) { entries[index].emptyWhenLeft = field.isEmpty && entries[index].place.holds(field) }
    }

    private mutating func isNoLongerFree(_ field: AgentField) {
        for index in mayBe(field) { entries[index].emptyWhenLeft = false }
    }

    private func mayBe(_ field: AgentField) -> [Int] {
        guard !field.tellsItsConversation else { return inPane(field) }
        let isOnlyOpening = field.isEmpty && !field.justTyped && !field.composing
        return inApp(field.app).filter { !isOnlyOpening || entries[$0].place.place.label == field.place?.label }
    }

    public mutating func left(_ field: AgentField) {
        if !field.isEmpty { isNoLongerFree(field) }
    }

    private func inPane(_ field: AgentField) -> [Int] { inPane(field.pane, of: field.app) }

    private func inPane(_ pane: AgentPane, of app: String) -> [Int] {
        inApp(app).filter { entries[$0].place.pane.isSame(as: pane) }
    }

    private func inApp(_ app: String) -> [Int] { entries.indices.filter { entries[$0].place.app == app } }

    public mutating func typed(in app: String) {
        for index in inApp(app) { (entries[index].emptyWhenLeft, entries[index].usedSinceDraft) = (false, true) }
    }

    public mutating func used(_ app: String) {
        for index in inApp(app) { (entries[index].usedSinceDraft, entries[index].mayBeSentSinceDraft) = (true, true) }
    }

    public mutating func draft(for field: AgentField) -> Draft? {
        guard let index = indexToPut(in: field), let text = entries[index].unseen else { return nil }
        (entries[index].usedSinceDraft, entries[index].mayBeSentSinceDraft) = (false, false)
        return Draft(id: entries[index].id, text: text)
    }

    private mutating func indexToPut(in field: AgentField) -> Int? {
        if field.inFront { sawInFront(field) } else if field.justOpened { isNoLongerFree(field) }
        if field.inFront ? !field.tellsItsConversation : field.text != nil { left(field) }
        guard !field.secure, !field.composing, field.text != nil else { return nil }
        let here = here(field)
        if let index = here.first(where: { isTaken(entries[$0], by: field) }) { return checked(index, in: field) }
        guard field.isEmpty, !field.isInUse, let index = here.first(where: { isReady(entries[$0]) }),
            entries[index].emptyWhenLeft || entries[index].place.isMail
        else { return nil }
        guard entries[index].refusals > 0, entries[index].mayBeSentSinceDraft else { return index }
        giveUp(entries.remove(at: index))
        return nil
    }

    private func isReady(_ entry: Entry) -> Bool {
        if case .ready = entry.stage { return true }
        return false
    }

    private func isTaken(_ entry: Entry, by field: AgentField) -> Bool {
        switch entry.stage {
        case .put: return true
        case let .ready(text): return entry.refusals > 0 && field.holds(text)
        case .asked, .working: return false
        }
    }

    private mutating func checked(_ index: Int, in field: AgentField) -> Int? {
        saw(field)
        guard field.inFront, case let .put(put) = entries[index].stage else { return nil }
        let mayTryAgain = !put.seen && !put.again && !entries[index].usedSinceDraft && !entries[index].place.isMail
        if field.isEmpty, mayTryAgain { return field.isInUse ? nil : index }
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
        let place = entries[index].place
        for other in inPane(place.pane, of: place.app) { entries[other].emptyWhenLeft = false }
        var again = false
        if case .put = entries[index].stage { again = true }
        guard wrote || again else {
            entries[index].refusals += 1
            if entries[index].refusals == Self.mostRefusals { giveUp(entries.remove(at: index)) }
            return
        }
        entries[index].stage = .put(Putting(text: draft.text, seen: wrote && seen, again: again))
    }
}

extension AgentSession {
    public var succeeded: Bool { progress == .done && !isCutShort }
}

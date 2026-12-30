import Foundation

public final class AutocompleteLine {
    public enum Action: Equatable, Sendable {
        case show(String)
        case hide
        case put(String)
        case read(id: Int)
        case wait(token: Int, seconds: TimeInterval)
        case notice(String)
    }

    public struct Field: Equatable, Sendable {
        public var before: String
        public var after: String?
        public var selection: Range<Int>?
        public var selects: Bool

        public init(before: String, after: String?, selection: Range<Int>? = nil, selects: Bool = false) {
            self.before = before
            self.after = after
            self.selection = selection
            self.selects = selects
        }

        var context: FieldContext {
            let text = after.map { FieldText(before: before, after: $0) }
            return FieldContext(
                read: text == nil ? [.secure, .selectedRange] : [.secure, .selectedRange, .text],
                selectedRange: selection, text: text)
        }
    }

    public enum Standing: Equatable, Sendable {
        case here
        case notYet
        case elsewhere
    }

    private final class Held {
        var moved = false
        var secure = false
    }

    static let comparedUnits = 200

    private let session: InputSession
    private let held = Held()
    private var place: Field?
    private var earlier: Field?

    public init(
        store: AutocompleteStore, converter: Converter, loadSettings: @escaping () -> Config,
        appName: @escaping (String) -> String? = { _ in nil }, uptime: (() -> TimeInterval)? = nil,
        inlineAnswerPlace: @escaping () -> InlineAnswer.Place = { .current },
        adjust: (inout SessionServices) -> Void = { _ in },
        deliver: @escaping @Sendable (SessionEvent) -> Void
    ) {
        var services = SessionServices(converter: converter, loadSettings: loadSettings)
        services.autocomplete = store
        services.appName = appName
        services.inlineAnswerPlace = inlineAnswerPlace
        services.parseReminder = { ReminderDraft(title: $0) }
        services.buttonUsedWithin = { [held] _ in held.moved }
        services.secureInputActive = { [held] in held.secure }
        if let uptime { services.uptime = uptime }
        adjust(&services)
        session = InputSession(services: services, deliver: deliver)
    }

    public var shown: String? {
        guard let suggestion = session.autocomplete.suggestion, !suggestion.hidden else { return nil }
        return suggestion.text
    }

    public func focus(_ field: FieldInfo, keepsNothing: Bool) -> [Action] {
        collect {
            (place, earlier) = (nil, nil)
            (held.moved, held.secure) = (false, keepsNothing || field.secure)
            session.fieldLeft()
            (session.keyContext, session.keyField, session.passwordField) = (nil, field, .no)
            session.services.autocomplete.saw(switch: session.services.loadSettings().autocomplete)
            session.autocompleteFocused()
        }
    }

    public func leave() -> [Action] {
        collect {
            (place, earlier) = (nil, nil)
            session.autocompleteLeft(.unseen)
            (session.keyContext, session.autocomplete.request, session.autocomplete.told) = (nil, nil, nil)
        }
    }

    public func close() {
        session.autocompleteLeft(.unseen)
        session.tasks.close()
    }

    public func settingsChanged() -> [Action] {
        collect {
            let config = session.services.loadSettings()
            session.services.autocomplete.saw(switch: config.autocomplete)
            session.autocompleteTakeSettings(config)
            session.autocompleteSettle()
        }
    }

    public func key(_ event: KeyEvent, in field: Field, seen: Bool = true) -> (handled: Bool, actions: [Action]) {
        var taken: Bool?
        let actions = collect {
            if !seen, event.key == .tab || event.key == .escape { session.autocompleteEnded(.unseen) }
            session.keyContext = field.context
            held.moved = field.selects || place.map { !Self.same($0, field) } ?? false
            taken = session.autocompleteBeforeKey(event)
            held.moved = false
            (earlier, place) = (field, taken == true && event.key == .escape ? field : nil)
        }
        if taken == true, case let .put(text)? = actions.first(where: { if case .put = $0 { true } else { false } }) {
            place = Self.typed(text, in: field)
        }
        return (taken ?? false, actions)
    }

    public func typed(_ event: KeyEvent, handled: Bool, inserted: String, composing: Bool) -> [Action] {
        collect {
            guard !composing else {
                session.autocomplete.keyOpen = false
                return session.autocompleteHeldBack(.dismissed)
            }
            if !inserted.isEmpty { place = earlier.map { Self.typed(inserted, in: $0) } }
            session.autocompleteAfterKey(event, handled: handled, inserted: inserted)
        }
    }

    public func read(_ field: Field?, id: Int) -> [Action] {
        guard let field, !field.selects else { return [] }
        return collect {
            (place, earlier) = (field, nil)
            session.fieldRead(field.context, id: id, focus: session.fieldSession)
        }
    }

    public func received(_ event: SessionEvent) -> [Action] { actions(session.handle(event).outputs) }

    public func standing(in field: Field) -> Standing {
        guard let place, !field.selects else { return .elsewhere }
        if Self.same(place, field) { return .here }
        return earlier.map { Self.same($0, field) } ?? false ? .notYet : .elsewhere
    }

    private static func typed(_ text: String, in field: Field) -> Field { Field(before: field.before + text, after: field.after) }

    private static func same(_ a: Field, _ b: Field) -> Bool {
        if let one = a.selection, let other = b.selection, one != other { return false }
        let (one, other) = (plain(a.before), plain(b.before))
        let shorter = min(one.utf16.count, other.utf16.count)
        guard one == other || shorter >= comparedUnits && (one.hasSuffix(other) || other.hasSuffix(one)) else { return false }
        guard let after = a.after, let now = b.after else { return true }
        return restOfLine(after) == restOfLine(now)
    }

    private static func plain(_ text: String) -> String {
        text.replacingOccurrences(of: "\r\n", with: "\n").replacingOccurrences(of: "\r", with: "\n")
            .replacingOccurrences(of: "\u{A0}", with: " ")
    }

    private static func restOfLine(_ after: String) -> String { String(plain(after).prefix { $0 != "\n" }) }

    private func collect(_ body: () -> Void) -> [Action] { actions(session.collect(body)) }

    private func actions(_ outputs: [SessionOutput]) -> [Action] {
        outputs.compactMap { output in
            switch output {
            case let .ghost(text?): .show(text)
            case .ghost(nil): .hide
            case let .commit(text): .put(text)
            case let .readField(id, _): .read(id: id)
            case let .startTimer(.autocomplete(token), after): .wait(token: token, seconds: after)
            case let .notice(text): .notice(text)
            default: nil
            }
        }
    }
}

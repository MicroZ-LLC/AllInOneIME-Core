import Foundation

public final class ClipboardList {
    public enum Action: Equatable, Sendable {
        case read(id: Int)
        case put(String)
        case putImage(id: String)
        case pasteIntoApp
        case pasteItself
        case notice(String)
        case redraw
    }

    public struct Response: Equatable, Sendable {
        public var handled: Bool?
        public var actions: [Action]
    }

    public static let opensWith: Modifiers = .control

    private let session: InputSession
    private var inCommand = false

    public init(services history: ClipboardHistoryServices, loadSettings: @escaping () -> Config,
                deliver: @escaping @Sendable (SessionEvent) -> Void) {
        var services = SessionServices(loadSettings: loadSettings)
        services.clipboardHistory = history
        session = InputSession(services: services, deliver: deliver)
    }

    public var shown: Bool { session.clipboardShown }
    public var active: Bool { shown || session.clipboard.reading != nil }

    public static func opens(_ event: KeyEvent) -> Bool {
        event.modifiers.subtracting(.capsLock).subtracting(.sides) == opensWith
            && event.charactersIgnoringModifiers.lowercased() == "v"
    }

    public func key(_ event: KeyEvent, inCommand command: Bool) -> Response {
        if Self.opens(event), event.isRepeat { return Response(handled: active ? true : nil, actions: []) }
        if Self.opens(event) { return active ? pasteAgain() : open(inCommand: command) }
        guard active else { return Response(handled: nil, actions: []) }
        let event = Self.withoutHeldControl(event)
        if inCommand, !Self.movesInCommand(event) {
            return Response(handled: nil, actions: hide())
        }
        var handled: Bool?
        let actions = collect { handled = session.clipboardBeforeKey(event, FieldContext()) }
        return Response(handled: handled, actions: actions)
    }

    public func received(_ event: SessionEvent) -> [Action] {
        actions(session.handle(event).outputs)
    }

    public func pick(_ index: Int) -> [Action] {
        collect { _ = session.clipboardPick(index - session.clipboard.top) }
    }

    public func scroll(_ steps: Int) -> [Action] {
        collect { _ = session.clipboardScroll(steps) }
    }

    public func hide() -> [Action] {
        guard active else { return [] }
        return collect { session.clipboardHide() } + [.redraw]
    }

    public func panel() -> PanelModel? {
        session.clipboard.command = inCommand
        defer { session.clipboard.command = false }
        return session.clipboardPanel()
    }

    private func open(inCommand command: Bool) -> Response {
        guard session.services.loadSettings().clipboardHistoryOn else { return Response(handled: nil, actions: []) }
        (inCommand, session.notice) = (command, nil)
        session.clipboard.reads += 1
        let id = -session.clipboard.reads
        session.clipboard.reading = (id, false)
        return Response(handled: true, actions: [.read(id: id)])
    }

    private func pasteAgain() -> Response {
        let command = inCommand
        return Response(handled: command, actions: hide() + (command ? [.pasteItself] : []))
    }

    private static func withoutHeldControl(_ event: KeyEvent) -> KeyEvent {
        guard movesInCommand(event), event.modifiers.contains(.control) else { return event }
        var event = event
        event.modifiers.subtract([.control, .leftControl, .rightControl])
        return event
    }

    private static func movesInCommand(_ event: KeyEvent) -> Bool {
        switch event.key {
        case .arrow, .enter, .keypadEnter, .tab, .escape: true
        default: false
        }
    }

    private func collect(_ body: () -> Void) -> [Action] { actions(session.collect(body)) }

    private func actions(_ outputs: [SessionOutput]) -> [Action] {
        outputs.compactMap { [inCommand] output in
            switch output {
            case let .commit(text): .put(text)
            case let .platform(.pasteImage(id)): .putImage(id: id)
            case .platform(.passPasteKey): inCommand ? .pasteItself : .pasteIntoApp
            case let .notice(text): .notice(text)
            case .panel: .redraw
            default: nil
            }
        }
    }
}

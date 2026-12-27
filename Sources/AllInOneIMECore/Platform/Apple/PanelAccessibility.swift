#if canImport(AppKit)
import AppKit

@MainActor
public protocol PanelAccessibilityButton: AnyObject {
    var accessibilityButton: (frame: NSRect, press: @MainActor @Sendable () -> Void)? { get }
}

@MainActor
public final class PanelAccessibility {
    public static let delay: TimeInterval = 0.2

    private weak var view: NSView?
    private var elements: [NSAccessibilityElement]?
    private var madeFor: [NSRect] = []
    private var pending: DispatchWorkItem?
    private var unsaid: String?

    public init(view: NSView) {
        self.view = view
    }

    public static var listLabel: String { tr("候选", "Candidates") }

    public static var settingsLabel: String { tr("AllInOneIME 设置", "AllInOneIME Settings") }

    public static func label(_ row: PanelModel.Row) -> String {
        let who: String
        switch row.chatLine {
        case let .question(badge, _, _)?, let .answer(badge, _)?: who = badge
        case .version?, nil: who = ""
        }
        var glyph = ""
        if case let .emoji(drawn, fallback: .command)? = row.icon?.glyph { glyph = drawn }
        return [row.label, row.roundName ?? "", who, glyph, row.said, row.comment, row.marks?.spoken ?? ""].filter { !$0.isEmpty }.joined(
            separator: " ")
    }

    public func changed(from old: PanelModel, to model: PanelModel, say: @escaping (String) -> Void) {
        elements = nil
        let news = model.saidNow(after: old)
        guard news != nil || Self.spoken(model) != Self.spoken(old) || model.highlighted != old.highlighted else { return }
        unsaid = news ?? unsaid
        pending?.cancel()
        let work = DispatchWorkItem { [weak self] in
            let text = [self?.unsaid, Self.spoken(model)].compactMap { $0 }.filter { !$0.isEmpty }.joined(separator: "\n")
            self?.pending = nil
            self?.unsaid = nil
            if !text.isEmpty { say(text) }
        }
        pending = work
        DispatchQueue.main.asyncAfter(deadline: .now() + Self.delay, execute: work)
    }

    public func cancel() {
        pending?.cancel()
        (pending, unsaid) = (nil, nil)
    }

    static func spoken(_ model: PanelModel) -> String? {
        if let index = model.highlighted, model.rows.indices.contains(index) { return label(model.rows[index]) }
        if model.statusIcon != nil, let heard = model.input?.text, !heard.isEmpty { return heard }
        if let chat = model.chat, let said = chatSpoken(model, chat) { return said }
        return model.statusText ?? model.rows.first.map(label)
    }

    static func chatSpoken(_ model: PanelModel, _ chat: PanelModel.Chat) -> String? {
        if case .error = model.status { return nil }
        let answer = model.rows.indices.dropFirst(chat.current).first { index in
            guard case .answer? = model.rows[index].chatLine else { return false }
            return !model.rows[index].said.isEmpty
        }
        let rows = [answer, chat.inserts == answer ? nil : chat.inserts].compactMap { $0 }.filter(model.rows.indices.contains)
        guard !rows.isEmpty else { return nil }
        return (rows.map { label(model.rows[$0]) } + [tr("\(chat.placeholder)，已选中", "\(chat.placeholder) selected")])
            .joined(separator: "\n")
    }

    public func children(
        _ model: PanelModel, rowFrame: (Int) -> NSRect?, headerFrame: NSRect? = nil, statusFrame: NSRect?,
        footerFrame: NSRect?, settings: (frame: NSRect, press: @MainActor @Sendable () -> Void)? = nil
    ) -> [Any] {
        guard let view else { return [] }
        let button = (view as? PanelAccessibilityButton)?.accessibilityButton
        let rows = model.rows.indices.compactMap { index in rowFrame(index).map { (index, $0) } }
        let key =
            rows.map(\.1) + [
                headerFrame ?? .zero, statusFrame ?? .zero, footerFrame ?? .zero, view.bounds, button?.frame ?? .zero,
                settings?.frame ?? .zero,
            ]
        if let elements, key == madeFor { return elements }
        var made: [NSAccessibilityElement] = []
        if let button, let shown = model.chat?.continueButton {
            let pressed = PressElement()
            pressed.press = button.press
            pressed.setAccessibilityHelp(shown.hint)
            made.append(element(.button, shown.accessibilityLabel, frame: button.frame, in: view, made: pressed))
        }
        if let header = model.headerText, let headerFrame { made.append(element(.staticText, header, frame: headerFrame, in: view)) }
        for (index, frame) in rows {
            let row = model.rows[index]
            made.append(element(.row, Self.label(row), frame: frame, in: view, selected: index == model.highlighted, enabled: !row.saysWhy))
        }
        if let status = model.statusText { made.append(element(.staticText, status, frame: statusFrame ?? .zero, in: view)) }
        let footer = model.spokenFooter
        if !footer.isEmpty { made.append(element(.staticText, footer, frame: footerFrame ?? .zero, in: view)) }
        if let settings {
            let pressed = PressElement()
            pressed.press = settings.press
            made.append(element(.button, Self.settingsLabel, frame: settings.frame, in: view, made: pressed))
        }
        (elements, madeFor) = (made, key)
        return made
    }

    private func element(
        _ role: NSAccessibility.Role, _ label: String, frame: NSRect, in view: NSView, selected: Bool = false,
        enabled: Bool = true, made element: NSAccessibilityElement = NSAccessibilityElement()
    ) -> NSAccessibilityElement {
        element.setAccessibilityRole(role)
        element.setAccessibilityLabel(label)
        element.setAccessibilityParent(view)
        element.setAccessibilitySelected(selected)
        element.setAccessibilityEnabled(enabled)
        let y = view.isFlipped ? view.bounds.height - frame.maxY : frame.minY
        element.setAccessibilityFrameInParentSpace(NSRect(x: frame.minX, y: y, width: frame.width, height: frame.height))
        return element
    }

    private final class PressElement: NSAccessibilityElement {
        var press: (@MainActor @Sendable () -> Void)?

        override func accessibilityPerformPress() -> Bool {
            guard let press else { return false }
            MainActor.assumeIsolated { press() }
            return true
        }
    }

    public static func announce(_ text: String) {
        guard NSWorkspace.shared.isVoiceOverEnabled else { return }
        NSAccessibility.post(
            element: NSApp as Any, notification: .announcementRequested,
            userInfo: [.announcement: text, .priority: NSAccessibilityPriorityLevel.high.rawValue])
    }
}
#endif

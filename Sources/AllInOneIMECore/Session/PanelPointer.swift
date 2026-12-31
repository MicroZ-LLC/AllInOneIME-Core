public final class PanelPointer<ChipPart> {
    public struct Handlers {
        public var select: ((Int) -> Void)?
        public var delete: ((Int) -> Void)?
        public var scroll: ((Int) -> Void)?
        public var chip: ((ChipPart) -> Void)?
        public var handoff: ((Int) -> Void)?
        public var caret: ((Int) -> Void)?
        public var text: ((ChatTextSelection?) -> Void)?
        public var settings: (() -> Void)?

        public init(
            select: ((Int) -> Void)?, delete: ((Int) -> Void)?, scroll: ((Int) -> Void)?, chip: ((ChipPart) -> Void)?,
            handoff: ((Int) -> Void)?, caret: ((Int) -> Void)? = nil, text: ((ChatTextSelection?) -> Void)? = nil,
            settings: (() -> Void)? = nil
        ) {
            self.select = select
            self.delete = delete
            self.scroll = scroll
            self.chip = chip
            self.handoff = handoff
            self.caret = caret
            self.text = text
            self.settings = settings
        }

        public static var none: Handlers { Handlers(select: nil, delete: nil, scroll: nil, chip: nil, handoff: nil, caret: nil) }

        public static func session(
            _ send: @escaping (SessionEvent) -> Void, rows: Bool = false,
            chip: ((ChipPart) -> Void)? = nil
        ) -> Handlers {
            Handlers(
                select: rows ? { send(.pick($0)) } : nil, delete: rows ? { send(.delete($0)) } : nil,
                scroll: { send(.scroll($0)) }, chip: chip, handoff: rows ? { send(.handoff($0)) } : nil,
                caret: rows ? { send(.placeCaret($0)) } : nil, text: rows ? { send(.selectText($0)) } : nil,
                settings: rows ? { send(.openSettings) } : nil)
        }
    }

    public private(set) weak var owner: AnyObject?
    public private(set) var handlers = Handlers.none

    public init() {}

    public func take(by owner: AnyObject?, _ handlers: Handlers) {
        self.owner = owner
        self.handlers = handlers
    }

    public func clicked(_ row: Int) { handlers.select?(row) }
    public func rightClicked(_ row: Int) { handlers.delete?(row) }
    public func scrolled(_ rows: Int) { handlers.scroll?(rows) }
    public func chipClicked(_ part: ChipPart) { handlers.chip?(part) }
    public func handoffClicked(_ digit: Int) { handlers.handoff?(digit) }
    public func caretClicked(_ index: Int) { handlers.caret?(index) }
    public func settingsClicked() { handlers.settings?() }
    public func textSelected(_ selection: ChatTextSelection?) { handlers.text?(selection) }
}

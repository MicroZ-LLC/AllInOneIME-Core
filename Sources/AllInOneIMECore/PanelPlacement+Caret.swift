import Foundation

public struct ScreenInfo: Equatable, Sendable {
    public var frame: CGRect
    public var visibleFrame: CGRect

    public init(frame: CGRect, visibleFrame: CGRect) {
        (self.frame, self.visibleFrame) = (frame, visibleFrame)
    }
}

extension PanelPlacement {
    public enum Side: Equatable, Sendable {
        case below, above
    }

    public static let caretGap: CGFloat = 4
    public static let assumedScreen = CGRect(x: 0, y: 0, width: 1440, height: 900)
    static let pointerLine: CGFloat = 18

    public static func frame(caret: CGRect, panel: CGSize, screens: [ScreenInfo]) -> CGRect {
        atCaret(panel, caret: caret, screens: screens).frame
    }

    public static func atCaret(
        _ size: CGSize, caret: CGRect, screens: [ScreenInfo], textInset: CGFloat = 0,
        keeping kept: Side? = nil, pointer: CGPoint? = nil
    ) -> (frame: CGRect, side: Side) {
        let anchor = usable(caret, screens: screens, pointer: pointer)
        let visible = screen(for: anchor, among: screens)?.visibleFrame ?? assumedScreen
        let below = anchor.minY - caretGap - size.height, above = anchor.maxY + caretGap
        let roomBelow = below >= visible.minY, roomAbove = above + size.height <= visible.maxY
        let side: Side =
            kept == .above && roomAbove
            ? .above
            : roomBelow
                ? .below
                : roomAbove
                    ? .above
                    : anchor.minY - visible.minY >= visible.maxY - anchor.maxY ? .below : .above
        let x = min(max(anchor.minX - textInset, visible.minX), visible.maxX - size.width)
        let y = min(max(side == .below ? below : above, visible.minY), visible.maxY - size.height)
        return (CGRect(origin: CGPoint(x: x, y: y), size: size), side)
    }

    public static func screen(for caret: CGRect, among screens: [ScreenInfo]) -> ScreenInfo? {
        let middle = CGPoint(x: caret.midX, y: caret.midY)
        if let on = screens.first(where: { $0.frame.contains(middle) }) { return on }
        return screens.min { distance(from: middle, to: $0.frame) < distance(from: middle, to: $1.frame) }
    }

    public static func usable(_ caret: CGRect, screens: [ScreenInfo], pointer: CGPoint? = nil) -> CGRect {
        let finite = caret.origin.x.isFinite && caret.origin.y.isFinite && caret.width.isFinite && caret.height.isFinite
        guard !finite || caret.origin == .zero else { return caret }
        let main = screens.first?.visibleFrame ?? assumedScreen
        let point = pointer ?? CGPoint(x: main.midX, y: main.midY)
        return CGRect(x: point.x, y: point.y - pointerLine, width: 0, height: pointerLine)
    }

    public static func onTheSameLine(_ a: CGRect, _ b: CGRect, screens: [ScreenInfo], pointer: CGPoint? = nil) -> Bool {
        let (a, b) = (usable(a, screens: screens, pointer: pointer), usable(b, screens: screens, pointer: pointer))
        return b.midY >= a.minY - 1 && b.midY <= a.maxY + 1
    }

    private static func distance(from point: CGPoint, to rect: CGRect) -> CGFloat {
        let dx = max(rect.minX - point.x, 0, point.x - rect.maxX), dy = max(rect.minY - point.y, 0, point.y - rect.maxY)
        return (dx * dx + dy * dy).squareRoot()
    }
}

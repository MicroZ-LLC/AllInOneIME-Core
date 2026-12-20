import Foundation
import Testing
import AllInOneIMECore

struct PanelPlacementCaretTests {
    let main = ScreenInfo(frame: CGRect(x: 0, y: 0, width: 1440, height: 900), visibleFrame: CGRect(x: 0, y: 70, width: 1440, height: 805))
    let left = ScreenInfo(frame: CGRect(x: -1920, y: 0, width: 1920, height: 1080),
                          visibleFrame: CGRect(x: -1920, y: 0, width: 1920, height: 1055))
    let panel = CGSize(width: 300, height: 200)
    let line = CGRect(x: 640, y: 420, width: 1, height: 18)

    @Test func underTheCaretWhereItFits() {
        let placed = PanelPlacement.atCaret(panel, caret: line, screens: [main])
        #expect(placed.side == .below)
        #expect(placed.frame == CGRect(x: 640, y: 420 - PanelPlacement.caretGap - 200, width: 300, height: 200))
        #expect(PanelPlacement.frame(caret: line, panel: panel, screens: [main]) == placed.frame)
    }

    @Test func aboveTheCaretWhereItDoesNotFitBelow() {
        let low = CGRect(x: 640, y: 120, width: 1, height: 18)
        let placed = PanelPlacement.atCaret(panel, caret: low, screens: [main])
        #expect(placed.side == .above)
        #expect(placed.frame.minY == low.maxY + PanelPlacement.caretGap)
    }

    @Test func theSideItIsOnIsKeptWhereItFits() {
        #expect(PanelPlacement.atCaret(panel, caret: line, screens: [main], keeping: .above).side == .above)
        let high = CGRect(x: 640, y: 800, width: 1, height: 18)
        #expect(PanelPlacement.atCaret(panel, caret: high, screens: [main], keeping: .above).side == .below)
    }

    @Test func tooTallGoesOnTheSideWithMoreRoom() {
        let huge = CGSize(width: 300, height: 900)
        let low = CGRect(x: 640, y: 200, width: 1, height: 18), high = CGRect(x: 640, y: 700, width: 1, height: 18)
        #expect(PanelPlacement.atCaret(huge, caret: low, screens: [main]).side == .above)
        #expect(PanelPlacement.atCaret(huge, caret: high, screens: [main]).side == .below)
        let frame = PanelPlacement.frame(caret: high, panel: huge, screens: [main])
        #expect(frame.minY == main.visibleFrame.maxY - huge.height, "its top kept on the screen: \(frame)")
    }

    @Test func keptInsideTheVisiblePart() {
        #expect(PanelPlacement.atCaret(panel, caret: line, screens: [main], textInset: 12).frame.minX == 628)
        let edge = CGRect(x: 1400, y: 420, width: 1, height: 18)
        #expect(PanelPlacement.frame(caret: edge, panel: panel, screens: [main]).maxX == main.visibleFrame.maxX)
        let start = CGRect(x: 2, y: 420, width: 1, height: 18)
        #expect(PanelPlacement.atCaret(panel, caret: start, screens: [main], textInset: 12).frame.minX == 0)
        let overDock = CGRect(x: 640, y: 80, width: 1, height: 18)
        #expect(PanelPlacement.frame(caret: overDock, panel: panel, screens: [main]).minY >= main.visibleFrame.minY)
    }

    @Test func onADisplayToTheLeft() {
        let caret = CGRect(x: -800, y: 500, width: 1, height: 18)
        let frame = PanelPlacement.frame(caret: caret, panel: panel, screens: [main, left])
        #expect(frame == CGRect(x: -800, y: 500 - PanelPlacement.caretGap - 200, width: 300, height: 200))
        let edge = CGRect(x: -100, y: 500, width: 1, height: 18)
        #expect(PanelPlacement.frame(caret: edge, panel: panel, screens: [main, left]).maxX == 0, "kept on the left display")
    }

    @Test func theScreenIsTheOneTheCaretsMiddleIsOn() {
        let upper = ScreenInfo(frame: CGRect(x: 0, y: 900, width: 1440, height: 900), visibleFrame: CGRect(x: 0, y: 900, width: 1440, height: 900))
        let straddling = CGRect(x: 100, y: 895, width: 1, height: 18)
        #expect(PanelPlacement.screen(for: straddling, among: [main, upper]) == upper)
        let frame = PanelPlacement.frame(caret: straddling, panel: panel, screens: [main, upper])
        #expect(frame.minY >= upper.visibleFrame.minY, "inside the upper screen: \(frame)")
    }

    @Test func offEveryScreenTheNearestOne() {
        let right = ScreenInfo(frame: CGRect(x: 1440, y: 0, width: 1920, height: 1080),
                               visibleFrame: CGRect(x: 1440, y: 0, width: 1920, height: 1055))
        let off = CGRect(x: 5000, y: 300, width: 1, height: 18)
        #expect(PanelPlacement.screen(for: off, among: [main, right]) == right)
        let frame = PanelPlacement.frame(caret: off, panel: panel, screens: [main, right])
        #expect(frame.maxX == right.visibleFrame.maxX && frame.minY == 300 - PanelPlacement.caretGap - 200)
        let farLeft = CGRect(x: -5000, y: 300, width: 1, height: 18)
        #expect(PanelPlacement.frame(caret: farLeft, panel: panel, screens: [main, right]).minX == 0)
        #expect(PanelPlacement.screen(for: off, among: []) == nil)
    }

    @Test func aCaretToldAsNothingGoesByThePointer() {
        let pointer = CGPoint(x: 700, y: 600)
        let underPointer = CGRect(x: 700, y: 582, width: 0, height: 18)
        #expect(PanelPlacement.usable(.zero, screens: [main], pointer: pointer) == underPointer)
        #expect(PanelPlacement.usable(CGRect(x: CGFloat.nan, y: 10, width: 0, height: 18), screens: [main], pointer: pointer) == underPointer)
        #expect(PanelPlacement.atCaret(panel, caret: .zero, screens: [main], pointer: pointer).frame.maxY == 582 - PanelPlacement.caretGap)
        #expect(PanelPlacement.usable(.zero, screens: [main]) == CGRect(x: 720, y: 472.5 - 18, width: 0, height: 18))
        let empty = CGRect(x: 100, y: 860, width: 0, height: 0)
        #expect(PanelPlacement.usable(empty, screens: [main], pointer: pointer) == empty)
    }

    @Test func noScreenKnown() {
        let frame = PanelPlacement.frame(caret: line, panel: panel, screens: [])
        #expect(frame == CGRect(x: 640, y: 216, width: 300, height: 200))
        #expect(PanelPlacement.assumedScreen.contains(frame))
    }

    @Test func onTheSameLine() {
        let further = line.offsetBy(dx: 30, dy: 0), next = line.offsetBy(dx: 0, dy: -22)
        #expect(PanelPlacement.onTheSameLine(line, further, screens: [main]))
        #expect(!PanelPlacement.onTheSameLine(line, next, screens: [main]))
    }
}

import Foundation

public struct CaretOffsetRead: Equatable, Sendable {
    private var reads = 0
    private var id: Int?
    private var focus = 0
    private var keysAtAsk = 0
    private var askedAt: TimeInterval = 0
    private var letGo: TimeInterval = 0
    private var answeredAt: TimeInterval = 0
    private var atPaste = false
    private var lastPasteAt: TimeInterval?
    private var keys = 0
    private var told: Int?
    public private(set) var asksOn = false

    public var secureOff = false
    var sentText: SentText?

    public init() {}

    public mutating func pasteSeen(at time: TimeInterval) { (lastPasteAt, sentText) = (time, nil) }

    public func pasteJustSeen(now: TimeInterval) -> Bool { lastPasteAt.map { now - $0 <= LastTyped.pasteWindow } ?? false }

    public mutating func keyCame() { keys += 1 }

    public mutating func keyLeftFieldAlone() { keys -= 1 }

    public mutating func ask(focus: Int, at time: TimeInterval, click: Bool = false, atFocus: Bool = false,
                             atPaste: Bool = false) -> Int {
        reads += 1
        (id, told, self.focus, keysAtAsk, askedAt) = (reads, nil, focus, keys, time)
        letGo = click || atFocus ? LastTyped.clickLetGo : 0
        (self.atPaste, asksOn) = (atPaste, true)
        return reads
    }

    public mutating func answer(_ offset: Int?, id: Int, focus: Int, at time: TimeInterval = ProcessInfo.processInfo.systemUptime) {
        guard id == self.id, focus == self.focus, keys == keysAtAsk else { return }
        (told, answeredAt) = (offset, time)
    }

    public mutating func textPutIn() { (told, asksOn, sentText) = (nil, false, nil) }

    func toldFilled(focus: Int) -> Bool { told == nil && answeredAt > askedAt && focus == self.focus }

    public func current(focus: Int, now: TimeInterval, keyCounted: Bool = true, sinceAnswer: Bool = false,
                        moved: (TimeInterval) -> Bool) -> Int? {
        let since = now - (sinceAnswer ? answeredAt : askedAt + letGo)
        guard let told, !atPaste, focus == self.focus, keys <= keysAtAsk + (keyCounted ? 1 : 0), !(since > 0 && moved(since)) else { return nil }
        return told
    }
}

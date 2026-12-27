import Foundation

public struct LastTyped: Equatable, Sendable {
    public private(set) var character: Character?
    public var runEnd: Character? { run.last?.character }
    private struct Item: Equatable, Sendable {
        var character: Character
        var typed: Bool
    }
    private var run: [Item] = []
    private var taken: [Item] = []
    public var deleted: [Character] { taken.map(\.character) }
    public private(set) var beforeRun: Character??
    private var beforeRunLetGo = false
    private var behindUnseen = false
    private var runStartUnknown = false
    private var caretAsked = false
    private var beforeRunAwaited: Int?
    private var beforeRunReads = 0
    private var away: String?
    private var restored = false
    private var restoredAt: TimeInterval = 0
    public private(set) var keptByClick = false
    private var deletedAt: TimeInterval?
    private var readAskedAt: TimeInterval?
    public private(set) var pastedAt: TimeInterval?
    public func pasteJustSeen(now: TimeInterval) -> Bool { pastedAt.map { now - $0 <= Self.pasteWindow } ?? false }
    public static let pasteWindow: TimeInterval = 0.5
    public private(set) var beforeRunIsSessionText = false
    private var sessionTextBefore = false
    public var caretOffsetRead = CaretOffsetRead()
    public static let runLimit = 64
    public private(set) var fieldCharacter: Character?
    public private(set) var insertedCharacter: Character?
    public private(set) var time: TimeInterval = 0 { didSet { ownClick = 0 } }
    public private(set) var ownClick: TimeInterval = 0

    public static let clickLetGo: TimeInterval = 1

    public init() {}

    public mutating func answered(
        _ key: KeyEvent, passedOn: Bool, inserted: String?, at time: TimeInterval,
        told: FieldContext.BeforeCaret = .unknown, staleHost: Bool = false
    ) {
        defer { if passedOn, inserted == nil, Self.deletesBackward(key) { deletedAt = time } }
        if passedOn || inserted != nil { deletedAt = nil }
        runStartUnknown = false
        if passedOn || inserted != nil { beforeRunAwaited = nil }
        let typed = key.printableText
        if passedOn, Self.deletesBackward(key) {
            if run.isEmpty, !taken.isEmpty, staleHost, beforeRun == nil || beforeRun == .some(nil) { return }
            guard let out = run.popLast() else { return forget() }
            taken = Array((taken + [out]).suffix(Self.runLimit))
            let clean = !taken.contains { !$0.typed }, last = run.last
            character = clean && last?.typed == true ? last?.character : nil
            fieldCharacter = character.flatMap { Self.asciiDigit(String($0)) }
            insertedCharacter = clean && last?.typed == false ? last?.character : nil
            self.time = time
        } else if passedOn {
            guard let typed, !typed.isEmpty else {
                let paste =
                    !key.modifiers.intersection([.command, .control]).isEmpty
                    && key.charactersIgnoringModifiers.lowercased() == "v"
                if paste { pasted(at: time) } else { forget(); self.time = time }
                return
            }
            if let inserted, !inserted.isEmpty { extend(Array(inserted.suffix(Self.runLimit + 1)), typedLast: false, at: time, told: told) }
            extend(Array(typed), typedLast: true, at: time, told: told)
            (fieldCharacter, insertedCharacter) = (Self.asciiDigit(typed), nil)
        } else if let inserted {
            putIn(inserted, typed: typed.map { inserted.hasSuffix($0) } ?? false, at: time, told: told)
        }
    }

    public mutating func pasted(at time: TimeInterval) {
        forget()
        pastedAt = time
        caretOffsetRead.pasteSeen(at: time)
        self.time = time
    }

    public mutating func putIn(_ text: String, typed: Bool = false, at time: TimeInterval, told: FieldContext.BeforeCaret = .unknown) {
        guard !text.isEmpty else { return }
        extend(Array(text.suffix(Self.runLimit + 1)), typedLast: typed, at: time, told: told)
        (fieldCharacter, insertedCharacter) = (Self.asciiDigit(text), text.last)
    }

    private mutating func extend(_ chars: [Character], typedLast: Bool, at time: TimeInterval, told: FieldContext.BeforeCaret) {
        deletedAt = nil
        if keptByClick {
            (taken, beforeRun, beforeRunLetGo, keptByClick, behindUnseen, beforeRunIsSessionText) = ([], nil, false, false, true, false)
        }
        let starts = startsRun, all = run + chars.enumerated().map { Item(character: $1, typed: typedLast && $0 == chars.count - 1) }
        let letGo = all.count - Self.runLimit
        if letGo > 0 {
            (beforeRun, beforeRunLetGo) = (.some(all[letGo - 1].character), true)
        } else if starts {
            (beforeRun, beforeRunLetGo) = (beforeCaret(told), false)
        }
        if starts { (beforeRunIsSessionText, sessionTextBefore) = (sessionTextBefore || pastedAt != nil, false) }
        (beforeRunAwaited, caretAsked) = (nil, false)
        (runStartUnknown, behindUnseen) = (starts && beforeRun == nil && !behindUnseen && chars.count == 1, behindUnseen && !starts)
        run = Array(all.suffix(Self.runLimit))
        (character, self.time, taken) = (typedLast ? run.last?.character : nil, time, [])
    }

    private var startsRun: Bool { run.isEmpty && taken.isEmpty }

    public var beforeTakenOutRun: Character?? {
        run.isEmpty && !taken.isEmpty && !beforeRunLetGo && !taken.contains { !$0.typed } ? beforeRun : nil
    }

    private func beforeCaret(_ told: FieldContext.BeforeCaret) -> Character?? {
        if let character { return character }
        if !taken.isEmpty { return beforeRun }
        if run.isEmpty, let beforeRun { return beforeRun }
        if !behindUnseen, let told = Self.character(told) { return told }
        return insertedCharacter.map { .some($0) }
    }

    public mutating func keyCame() {
        caretOffsetRead.keyCame()
        if !run.isEmpty { beforeRunAwaited = nil }
        if away != nil { forget() }
    }

    public mutating func blurred(app: String?, keeping: Bool) {
        guard away == nil else { return }
        if keeping, app != nil { away = app } else { forget() }
    }

    public mutating func focused(app: String?, at time: TimeInterval) {
        guard away != nil else {
            forget()
            return behindUnseen = false
        }
        if away == app { (away, restored, restoredAt) = (nil, true, time) }
    }

    public mutating func endRun(moved: (TimeInterval) -> Bool, now: TimeInterval, staleHost: Bool = false) {
        let since = now - max(time + ownClick, restored ? restoredAt + Self.clickLetGo : 0)
        restored = false
        guard !run.isEmpty || (!taken.isEmpty && !keptByClick), away == nil, since > 0, moved(since) else { return }
        pointed(staleHost: staleHost)
    }

    public mutating func pointed(staleHost: Bool) {
        guard away == nil else { return }
        let (out, before, letGo, own) = (taken, beforeRun, beforeRunLetGo, beforeRunIsSessionText)
        let whole = run.isEmpty
        forget()
        guard staleHost, whole, !out.isEmpty else { return }
        (taken, beforeRun, beforeRunLetGo, keptByClick, beforeRunIsSessionText) = (out, before, letGo, true, own)
    }

    public var tookPutIn: Bool { taken.contains { !$0.typed } }

    public func digitStandsBehind(_ told: Character?) -> Bool {
        guard let told, told != fieldCharacter else { return true }
        var typed = run.map(\.character)[...]
        while true {
            while let last = typed.last, Self.isDigit(last) { typed.removeLast() }
            guard told != typed.last ?? beforeRun.flatMap({ $0 }) else { return true }
            guard let mark = typed.popLast(), ".,:".contains(mark), let digit = typed.last, Self.isDigit(digit) else { return false }
        }
    }

    public func standsBeforeTheLastTyped(_ told: Character) -> Bool {
        guard let last = run.last?.character, last != told else { return false }
        return beforeRun.flatMap { $0 } == told || run.contains { $0.character == told }
    }

    private static func isDigit(_ character: Character) -> Bool { asciiDigit(String(character)) != nil }

    public func deletedJustNow(now: TimeInterval, moved: (TimeInterval) -> Bool) -> Bool {
        guard let deletedAt, away == nil else { return false }
        return !(now > deletedAt && moved(now - deletedAt))
    }

    public mutating func dropRead(moved: (TimeInterval) -> Bool, now: TimeInterval) {
        guard let asked = readAskedAt, run.isEmpty, taken.isEmpty, now > asked, moved(now - asked) else { return }
        (readAskedAt, beforeRunAwaited, beforeRun) = (nil, nil, nil)
    }

    public mutating func awaitBeforeRun(composing: Bool = false, at time: TimeInterval = 0) -> Int? {
        let caret =
            composing && run.isEmpty && taken.isEmpty && beforeRun == nil && !behindUnseen && !caretAsked
            && beforeRunAwaited == nil
        guard runStartUnknown || caret else { return nil }
        (runStartUnknown, caretAsked, beforeRunReads) = (false, caret, beforeRunReads + 1)
        if caret { readAskedAt = time }
        beforeRunAwaited = beforeRunReads
        return beforeRunReads
    }

    public mutating func toldBeforeRun(_ text: String?, id: Int) {
        guard id == beforeRunAwaited else { return }
        beforeRunAwaited = nil
        guard let text else { return }
        if run.isEmpty, taken.isEmpty { return beforeRun = .some(text.last) }
        guard let first = run.first?.character, run.count == 1, character == first, text.last == first else { return }
        beforeRun = .some(text.dropLast().last)
    }

    private static func character(_ told: FieldContext.BeforeCaret) -> Character?? {
        switch told {
        case .unknown: return nil
        case .nothing: return .some(nil)
        case let .text(text): return .some(text.last)
        }
    }

    public mutating func clicked() { ownClick = Self.clickLetGo }

    public mutating func forget(sessionText: Bool = false) {
        let ownLesson = away == nil
        restored = false
        (character, fieldCharacter, insertedCharacter, beforeRun, beforeRunAwaited, away) = (nil, nil, nil, nil, nil, nil)
        (readAskedAt, keptByClick, pastedAt, deletedAt) = (nil, false, nil, nil)
        (beforeRunIsSessionText, sessionTextBefore) = (false, sessionText)
        (behindUnseen, runStartUnknown, caretAsked) = (ownLesson && (behindUnseen || !taken.isEmpty), false, false)
        (run, taken) = ([], [])
    }

    public static func deletesBackward(_ key: KeyEvent) -> Bool {
        key.key == .backspace && key.modifiers.subtracting(.capsLock).isEmpty
    }

    public mutating func forget(after text: String, at time: TimeInterval) {
        forget(sessionText: true)
        (insertedCharacter, self.time) = (text.last, time)
    }

    public mutating func committed(_ text: String, at time: TimeInterval) {
        (character, fieldCharacter, insertedCharacter, self.time) = (nil, Self.asciiDigit(text), text.last, time)
        (run, taken, beforeRun, beforeRunAwaited, runStartUnknown, caretAsked) = ([], [], nil, nil, false, false)
        (readAskedAt, keptByClick, deletedAt) = (nil, false, nil)
        (beforeRunIsSessionText, sessionTextBefore) = (false, true)
    }

    private static func asciiDigit(_ text: String?) -> Character? {
        guard let last = text?.last, last >= "0", last <= "9" else { return nil }
        return last
    }

    public mutating func typedIn(_ text: String, at time: TimeInterval) {
        guard let last = text.last else { return }
        (character, fieldCharacter, insertedCharacter, self.time) = (last, Self.asciiDigit(text), last, time)
        (run, taken, beforeRun) = ([Item(character: last, typed: true)], [], text.dropLast().last.map { .some($0) })
        (beforeRunAwaited, runStartUnknown, beforeRunLetGo, caretAsked, keptByClick, deletedAt) = (nil, false, false, false, false, nil)
        (beforeRunIsSessionText, sessionTextBefore) = (true, false)
    }
}

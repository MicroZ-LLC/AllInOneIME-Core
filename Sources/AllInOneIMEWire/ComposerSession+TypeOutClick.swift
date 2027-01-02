import AllInOneIMECore
import Foundation

struct TypedBeforeClick {
    static let settles = 0.3
    static let compared = 20
    static let farthest = 200

    let stepsToTheEnd: Int

    init?(_ typed: String, endsAt end: Int, in context: WireContext) {
        guard !typed.isEmpty, context.comp == nil, let selection = context.selection, selection.isEmpty else { return nil }
        let (caret, typed) = (selection.lowerBound, Array(typed.utf16))
        var before = Array(context.before.utf16)
        let after = (context.after ?? "").utf16, passed = after.prefix(max(end - caret, 0)), between = before.suffix(max(caret - end, 0))
        guard passed.count == max(end - caret, 0), between.count == max(caret - end, 0), between.count <= Self.farthest else { return nil }
        stepsToTheEnd = String(decoding: passed, as: UTF16.self).count - String(decoding: between, as: UTF16.self).count
        before.removeLast(between.count)
        before += passed
        guard before.count >= min(typed.count, passed.count + Self.compared),
            zip(before.reversed(), typed.reversed()).allSatisfy({ Self.spaced($0) == Self.spaced($1) })
        else { return nil }
    }

    static func end(of typed: String, in context: WireContext) -> Int? {
        guard let caret = context.selection?.lowerBound, let after = context.after.map({ Array($0.utf16) }) else { return nil }
        let (before, typed) = (Array(context.before.utf16), Array(typed.utf16))
        guard !typed.isEmpty else { return nil }
        let places = starts(of: typed, in: before + after)
        if let place = places.first {
            let isAtTheCaret = (place...place + typed.count).contains(before.count)
            let isAllTold = caret == before.count && after.count < FieldLimits.after
            guard places.count == 1, isAtTheCaret || isAllTold else { return nil }
            return caret - before.count + place + typed.count
        }
        let passed = (0...typed.count).filter { passed in
            passed > before.count && caret > before.count && after.starts(with: typed[passed...])
                && before.elementsEqual(typed[..<passed].suffix(before.count))
        }
        return passed.count == 1 ? caret + typed.count - passed[0] : nil
    }

    static func stands(_ typed: String, rightBeforeTheCaretIn context: WireContext) -> Bool {
        context.selection?.isEmpty == true && context.before.withPlainNewlines.hasSuffix(typed.withPlainNewlines)
    }

    private static func starts(of typed: [UInt16], in text: [UInt16]) -> [Int] {
        text.indices.dropLast(typed.count - 1).filter { text[$0...].starts(with: typed) }
    }

    private static func spaced(_ unit: UInt16) -> UInt16 { unit == 0xA0 ? 0x20 : unit }
}

extension String {
    fileprivate var withPlainNewlines: String {
        replacingOccurrences(of: "\r\n", with: "\n").replacingOccurrences(of: "\r", with: "\n")
    }
}

struct CaretWalk {
    static let atOnce = 40
    static let takes = 0.6
    static let patience = 3

    let isForward: Bool
    private(set) var keys: Int
    let left: Int
    private var ahead: Int, pauses = 0

    init(_ steps: Int) {
        ahead = steps
        (isForward, keys) = (steps > 0, min(abs(steps), Self.atOnce))
        left = steps - (steps > 0 ? keys : -keys)
    }

    var back: Int { isForward ? -keys : keys }

    mutating func isStillOnItsWay(_ steps: Int) -> Bool {
        let isNearer = isForward ? steps < ahead : steps > ahead
        pauses = isNearer ? 0 : pauses + 1
        ahead = steps
        return pauses < Self.patience && (isForward ? steps > left : steps < left)
    }

    mutating func takes(_ key: Key, _ modifiers: Modifiers) -> Bool {
        guard keys > 0, key == .arrow(isForward ? .right : .left), modifiers.subtracting(.sides).subtracting(.capsLock).isEmpty else {
            return false
        }
        keys -= 1
        return true
    }
}

extension ComposerSession {
    public var caretWalks: Bool { typingOut?.walk.map { $0.keys > 0 } ?? false }

    func typingSettles() {
        if let out = typingOut, out.begun, out.typist == nil {
            typingOut?.start = context?.selection.map { $0.lowerBound - out.text.prefix(1).utf16.count }
        }
        typingOut?.settles = true
        typesNext(after: TypedBeforeClick.settles)
    }

    func typingEnds(in told: WireContext?) -> [Output] {
        guard let out = typingOut, out.settles || clickedWhileTyping() else { return typingStops(insertingRest: true) }
        guard !host.runsWhatIsTyped(self) else { return typingStops(insertingRest: true) }
        guard let told, let place = place(of: out, in: told), place.stepsToTheEnd == 0 else { return typingIsDropped() }
        context = told
        return typingStops(insertingRest: true)
    }

    func typingClicked(_ push: UInt32) {
        if typingOut?.push == push { typingOut?.clicked = true }
    }

    func typingLeaves(_ told: WireContext?) -> [Output] {
        guard let out = typingOut, !out.settles else { return typingOut == nil ? [] : typingEnds(in: told ?? context) }
        guard let told, !host.runsWhatIsTyped(self) else { return typingStops(insertingRest: true) }
        let progress = [(out.typist, out.begun)] + (out.push == nil ? [] : [out.beforePush])
        let places = progress.compactMap { place(of: out, typed: $0, in: told) }
        let typed = progress.map { out.typed(at: $0) }
        let isWhereItWas = clickedWhileTyping() ? staysAfterClick(places, typed, in: told) : staysInPlace(places, typed, in: told)
        return isWhereItWas ? typingStops(insertingRest: true) : typingIsDropped()
    }

    private func staysInPlace(_ places: [TypedBeforeClick], _ typed: [String], in told: WireContext) -> Bool {
        places.isEmpty || places.contains { $0.stepsToTheEnd == 0 } || standsAtTheCaret(typed, in: told)
    }

    private func staysAfterClick(_ places: [TypedBeforeClick], _ typed: [String], in told: WireContext) -> Bool {
        let stands = standsAtTheCaret(typed.filter { !$0.isEmpty }, in: told)
        if let newest = places.first {
            let onItsWay = (typed.first?.count ?? 0) - (typed.last?.count ?? 0)
            return newest.stepsToTheEnd == 0 || stands && newest.stepsToTheEnd != onItsWay
        }
        let tellsNothing = told.after == nil && (told.before + told.selText).isEmpty && (told.selection ?? 0..<0) == 0..<0
        return tellsNothing || stands || isAsLastTold(told)
    }

    private func isAsLastTold(_ told: WireContext) -> Bool {
        guard let context, let caret = told.selection, caret.isEmpty, caret == context.selection else { return false }
        return told.before.hasSuffix(context.before) || context.before.hasSuffix(told.before)
    }

    private func standsAtTheCaret(_ typed: [String], in told: WireContext) -> Bool {
        told.keepsNoDraft && typed.contains { TypedBeforeClick.stands($0, rightBeforeTheCaretIn: told) }
    }

    func restFollowsClick() {
        guard let id = typingOut?.id else { return }
        guard !host.runsWhatIsTyped(self) else { return send(typingStops(insertingRest: true)) }
        askField { [weak self] context in
            guard let self, let out = typingOut, out.id == id, out.push == nil else { return }
            guard let context else { return restIsRefused(out) }
            guard !field.secure, let place = place(of: out, in: context) else { return send(typingIsDropped()) }
            if var walk = out.walk, walk.left != place.stepsToTheEnd {
                guard walk.isStillOnItsWay(place.stepsToTheEnd) else { return send(typingIsDropped()) }
                typingOut?.walk = walk
                return typesNext(after: CaretWalk.takes)
            }
            self.context = context
            guard place.stepsToTheEnd == 0 else { return caretWalks(place.stepsToTheEnd) }
            let outputs = typingStops(insertingRest: true)
            guard !outputs.isEmpty else { return }
            (lastPush, restSent) = (nil, out)
            send(outputs)
            if let lastPush { puttingIn[lastPush] = { [weak self] in self?.restIsAnswered(id, ok: $0) } }
        }
    }

    private func caretWalks(_ steps: Int) {
        let walk = CaretWalk(steps)
        typingOut?.walk = walk
        host.perform(.moveCaret(back: walk.back, after: nil), in: self)
        typesNext(after: CaretWalk.takes)
    }

    private func restIsAnswered(_ id: Int, ok: Bool) {
        guard let out = restSent, out.id == id else { return }
        restSent = nil
        if !ok, typingOut == nil { restIsRefused(out) }
    }

    private func restIsRefused(_ refused: TypingOut) {
        guard isFocused, !field.secure else { return }
        var out = refused
        out.refusals += 1
        typingOut = out
        if out.hasGivenUp { send(typingIsDropped()) } else { typesNext(after: TypingOut.pause) }
    }

    private func place(of out: TypingOut, in context: WireContext) -> TypedBeforeClick? {
        place(of: out, typed: (out.typist, out.begun), in: context)
    }

    private func place(of out: TypingOut, typed progress: TypingOut.Progress, in context: WireContext) -> TypedBeforeClick? {
        guard out.focus == focusSerial, let start = context.keepsNoDraft ? 0 : out.start else { return nil }
        let typed = out.typed(at: progress)
        return ["\n", "\r\n", "\r"].lazy.compactMap { newline in
            let typed = typed.replacingOccurrences(of: "\n", with: newline)
            let end = context.keepsNoDraft ? TypedBeforeClick.end(of: typed, in: context) : start + typed.utf16.count
            return end.flatMap { TypedBeforeClick(typed, endsAt: $0, in: context) }
        }.first
    }

    func typingIsDropped() -> [Output] {
        typingForgotten()
        log("session \(sid): typing out: the rest dropped (after the click the field isn't known to be the same)")
        return []
    }
}

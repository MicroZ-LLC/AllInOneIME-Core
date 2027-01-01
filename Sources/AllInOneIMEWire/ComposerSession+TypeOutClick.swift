import AllInOneIMECore
import Foundation

struct TypedBeforeClick {
    static let settles = 0.3
    static let compared = 20

    let atTheEnd: WireContext
    private let passed: [UInt16], between: [UInt16]

    var hasMoved: Bool { !passed.isEmpty || !between.isEmpty }

    init?(_ typed: String, endsAt end: Int, in context: WireContext) {
        guard !typed.isEmpty, context.comp == nil, let selection = context.selection, selection.isEmpty else { return nil }
        let (caret, typed) = (selection.lowerBound, Array(typed.utf16))
        var (before, after) = (Array(context.before.utf16), Array((context.after ?? "").utf16))
        if caret <= end {
            guard after.count >= end - caret else { return nil }
            (passed, between) = (Array(after.prefix(end - caret)), [])
            before += passed
            after.removeFirst(passed.count)
        } else {
            guard before.count >= caret - end else { return nil }
            (passed, between) = ([], Array(before.suffix(caret - end)))
            before.removeLast(between.count)
            after = between + after
        }
        guard (passed + between).allSatisfy(Self.isPlain), before.count >= min(typed.count, passed.count + Self.compared),
            zip(before.reversed(), typed.reversed()).allSatisfy({ Self.spaced($0) == Self.spaced($1) })
        else { return nil }
        var context = context
        context.sel = [end, end]
        context.before = String(decoding: before, as: UTF16.self)
        if context.after != nil { context.after = String(decoding: after, as: UTF16.self) }
        atTheEnd = context
    }

    static func end(of typed: String, in context: WireContext) -> Int? {
        guard let caret = context.selection?.lowerBound, let after = context.after.map({ Array($0.utf16) }) else { return nil }
        let (before, typed) = (Array(context.before.utf16), Array(typed.utf16))
        let places = (0...typed.count).reversed().filter { passed in
            (passed <= before.count || caret > before.count) && after.starts(with: typed[passed...])
                && before.suffix(passed).elementsEqual(typed[..<passed].suffix(before.count))
        }
        guard !typed.isEmpty, let place = places.first, place == typed.count || places.count == 1 else { return nil }
        return caret + typed.count - place
    }

    private static func isPlain(_ unit: UInt16) -> Bool {
        unit == 0x09 || unit >= 0x20 && ![0x85, 0x2028, 0x2029, 0xFFFC].contains(unit)
    }

    private static func spaced(_ unit: UInt16) -> UInt16 { unit == 0xA0 ? 0x20 : unit }

    func fromTheCaret(_ outputs: [Output]) -> [Output] {
        guard hasMoved else { return outputs }
        var (deletes, text) = (0, [UInt16]())
        for case let .commit(new, before, _, _) in outputs {
            deletes += max(before - text.count, 0)
            text.removeLast(min(before, text.count))
            text += new.utf16
        }
        guard deletes > 0 || !text.isEmpty else { return [] }
        let kept = Array(passed.prefix(max(passed.count - deletes, 0)))
        let put = String(decoding: kept + text + between, as: UTF16.self)
        return [.commit(text: put, deleteBefore: between.count + max(deletes - passed.count, 0), deleteAfter: passed.count)]
    }
}

extension ComposerSession {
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
        guard let told, let place = place(of: out, in: told), !place.hasMoved else { return typingIsDropped() }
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
        let moved = !places.isEmpty && places.allSatisfy(\.hasMoved)
        return moved ? typingIsDropped() : typingStops(insertingRest: true)
    }

    func restFollowsClick() {
        guard let id = typingOut?.id else { return }
        guard !host.runsWhatIsTyped(self) else { return send(typingStops(insertingRest: true)) }
        askField { [weak self] context in
            guard let self, let out = typingOut, out.id == id, out.push == nil else { return }
            guard let context else { return restIsRefused(out) }
            guard !field.secure, let place = place(of: out, in: context) else { return send(typingIsDropped()) }
            self.context = place.atTheEnd
            let outputs = typingStops(insertingRest: true)
            self.context = place.hasMoved ? nil : context
            guard !outputs.isEmpty else { return }
            (lastPush, restSent) = (nil, out)
            send(place.fromTheCaret(outputs))
            if let lastPush { puttingIn[lastPush] = { [weak self] in self?.restIsAnswered(id, ok: $0) } }
        }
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

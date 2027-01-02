import AllInOneIMECore
import Foundation

final class WireTypingField: TypeOut.Field {
    private var context: WireContext?
    private let typed: (start: Int, text: String)
    private(set) var outputs: [Output] = []

    init(_ context: WireContext?, after typist: TypeOut.Typist? = nil, onItsWay: [Output] = []) {
        (self.context, typed) = (context, (typist?.start ?? 0, typist?.typing.text(from: 0) ?? ""))
        let (before, now) = (context?.before.utf16.reversed() ?? [], typed.text.utf16.reversed())
        let isThere = caret == typed.start + now.count && zip(before, now).allSatisfy { $0 == $1 }
        guard !isThere else { return }
        for case let .commit(text, before, _, _) in onItsWay { takes(text, deleteBefore: before) }
    }

    var caret: Int? {
        guard let selection = context?.selection, selection.isEmpty else { return nil }
        return selection.lowerBound
    }

    var length: Int? { nil }

    func read(_ range: NSRange) -> String? {
        guard let caret, let before = context?.before.utf16, range.upperBound <= caret else { return nil }
        let outOfSight = caret - before.count - range.location
        guard outOfSight > 0 else { return String(before.dropFirst(-outOfSight).prefix(range.length)) }
        let from = range.location - typed.start
        guard from >= 0, from + outOfSight <= typed.text.utf16.count else { return nil }
        let earlier = String(typed.text.utf16.dropFirst(from).prefix(min(outOfSight, range.length))) ?? ""
        return earlier + (String(before.prefix(max(range.length - outOfSight, 0))) ?? "")
    }

    func type(_ text: String) { commit(text, deleteBefore: 0) }

    func replace(_ range: NSRange, with text: String) {
        guard let caret, caret >= range.upperBound else { return }
        let after = caret - range.upperBound
        let kept = read(NSRange(location: range.upperBound, length: after)) ?? ""
        commit(text + kept, deleteBefore: caret - range.location)
    }

    private func commit(_ text: String, deleteBefore deleted: Int) {
        outputs.append(.commit(text: text, deleteBefore: deleted))
        takes(text, deleteBefore: deleted)
    }

    private func takes(_ text: String, deleteBefore deleted: Int) {
        guard let caret, var told = context else { return }
        let now = caret - deleted + text.utf16.count
        told.sel = [now, now]
        told.before = String(decoding: Array(told.before.utf16.dropLast(deleted)) + Array(text.utf16), as: UTF16.self)
        context = told
    }
}

struct TypingOut {
    typealias Progress = (typist: TypeOut.Typist?, begun: Bool)

    static let patience = 6
    static let pause = 0.02

    let id: Int, focus: UInt32
    let text: String
    let pace: Config
    let mistakes: Bool
    var typist: TypeOut.Typist?
    var begun = false
    var push: UInt32?, onItsWay: [Output] = []
    var beforePush: Progress = (nil, false)
    var isDue = false
    var refusals = 0
    var clicked = false, settles = false
    var start: Int?
    var walk: CaretWalk?
    var caretBack: Int?

    var hasGivenUp: Bool { refusals > Self.patience }

    var rest: String { typist?.rest ?? (begun ? String(text.dropFirst()) : text) }

    var firstDelay: Double { TypeOut.delays(for: String(text.prefix(1)), rate: pace.typeOutRate).first ?? 0 }

    func typed(at progress: Progress) -> String {
        (progress.begun ? String(text.prefix(1)) : "") + (progress.typist?.typing.text(from: 0) ?? "")
    }

    func start(in context: WireContext?) -> Int? {
        start ?? typist.map { $0.start - text.prefix(1).utf16.count } ?? context?.selection?.lowerBound
    }

    mutating func answered(ok: Bool) {
        (push, onItsWay) = (nil, [])
        refusals = ok ? 0 : refusals + 1
        if !ok { (typist, begun) = beforePush }
    }

    func makeTypist(from field: WireTypingField) -> TypeOut.Typist {
        let plan = TypeOut.plan(
            for: String(text.dropFirst()), rate: pace.typeOutRate, varies: pace.typeOutVaries,
            mistakes: mistakes && field.caret != nil)
        return TypeOut.Typist(plan, start: field.caret ?? 0)
    }
}

extension ComposerSession {
    func typeOut(_ text: String) -> [Output] {
        let terminal = host.runsWhatIsTyped(self)
        let moved = !terminal && typingOut != nil && clickedWhileTyping()
        let before = moved ? typingIsDropped() : typingStops(insertingRest: true)
        (typingUnsure, restSent) = (nil, nil)
        guard !text.isEmpty, isFocused, !leaving, !terminal || !Composer.actsInTerminal(text) else { return before + put(text) }
        let config = input.services.loadSettings()
        let mistakes = config.typeOutMistakes && !terminal && !input.services.learned.typosOff(in: field.app)
        typedOut += 1
        let out = TypingOut(id: typedOut, focus: focusSerial, text: text, pace: config, mistakes: mistakes)
        _ = clicked()
        typingOut = out
        typesNext(after: out.firstDelay)
        return before
    }

    func typingStops(insertingRest: Bool) -> [Output] {
        guard var out = typingOut else { return [] }
        typingOut = nil
        let field = WireTypingField(context, after: out.typist, onItsWay: out.onItsWay)
        let told = out.typed(at: (out.typist, out.begun))
        let rest = out.typist?.stopping(insertingRest: insertingRest, in: field, waiting: false) ?? (insertingRest ? out.rest : "")
        remembersTypos(out)
        let outputs = field.outputs + (rest.isEmpty ? [] : put(rest))
        if insertingRest { typingUnsure = TypingUnsure(out, told: told, in: context, then: outputs, keysBefore: keysTyped) }
        return outputs
    }

    func typingForgotten() { (typingOut, restSent, typingUnsure) = (nil, nil, nil) }

    func typingOutBeforeKey(_ key: ReadKey, _ told: WireContext?) -> (handled: Bool, outputs: [Output]) {
        typingAsksAgain()
        if key.key == .escape { restSent = nil }
        guard typingOut != nil, typingOut?.walk?.takes(key.key, key.modifiers) != true else { return (false, []) }
        return key.key == .escape ? (true, typingStops(insertingRest: false)) : (false, typingEnds(in: told))
    }

    func clickedWhileTyping() -> Bool { clicked() || typingOut?.clicked == true }

    func typesNext(after delay: Double) {
        guard let id = typingOut?.id else { return }
        host.later(delay) { [weak self] in
            self?.whenAlive { [weak self] in
                if let self, typingOut?.id == id { typesOn() }
            }
        }
    }

    private func typesOn() {
        guard var out = typingOut else { return }
        guard isFocused, !field.secure else { return send(typingStops(insertingRest: false)) }
        guard out.push == nil else {
            typingOut?.isDue = true
            return
        }
        guard !out.hasGivenUp else { return }
        guard !out.settles else { return restFollowsClick() }
        guard !clickedWhileTyping() else { return typingSettles() }
        let before = (out.typist, out.begun)
        let field = WireTypingField(context, after: out.typist)
        var delay = TypingOut.pause
        if !out.begun {
            (out.begun, out.start) = (true, context?.selection?.lowerBound)
            field.type(String(out.text.prefix(1)))
        } else if out.typist == nil {
            let typist = out.makeTypist(from: field)
            (out.typist, delay) = (typist, typist.nextDelay ?? delay)
            out.start = field.caret.map { $0 - out.text.prefix(1).utf16.count }
        } else if var typist = out.typist {
            let progress = typist.step(in: field)
            out.typist = typist
            if progress == .done { return typedToTheEnd(out) }
            if progress == .typed { delay = typist.nextDelay ?? delay }
        }
        typingOut = out
        types(field.outputs, undoneBy: before)
        typesNext(after: delay)
    }

    private func types(_ outputs: [Output], undoneBy before: TypingOut.Progress) {
        guard !outputs.isEmpty else { return }
        lastPush = nil
        send(outputs)
        typingOut?.beforePush = before
        typingOut?.push = lastPush
        typingOut?.onItsWay = outputs
        if lastPush == nil { typingOut?.answered(ok: false) }
    }

    func typingAnswered(_ push: UInt32, ok: Bool) {
        typingUnsureAnswered(push, ok: ok)
        guard var out = typingOut, out.push == push else { return }
        out.answered(ok: ok)
        let wasDue = out.isDue
        out.isDue = false
        typingOut = out
        if out.hasGivenUp { log("session \(sid): typing out: the field takes nothing; the rest waits for a key") }
        if wasDue { typesNext(after: ok ? 0 : TypingOut.pause) }
    }

    private func typedToTheEnd(_ out: TypingOut) {
        typingOut = nil
        remembersTypos(out)
        if let back = out.caretBack { host.perform(.moveCaret(back: back, after: nil), in: self) }
    }

    private func remembersTypos(_ out: TypingOut) {
        guard !textStaysHere, let typist = out.typist, typist.fieldFailed, input.services.learned.turnTyposOff(in: field.app) else {
            return
        }
        log("session \(sid): typing out: the field didn't take a typo's fix (\(typist.failure ?? "")); no typos there again")
    }
}

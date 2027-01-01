import AllInOneIMECore
import Foundation

final class WireTypingField: TypeOut.Field {
    private let context: WireContext?
    private let typed: (start: Int, text: String)
    private(set) var outputs: [Output] = []

    init(_ context: WireContext?, after typist: TypeOut.Typist? = nil) {
        (self.context, typed) = (context, (typist?.start ?? 0, typist?.typing.text(from: 0) ?? ""))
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

    func type(_ text: String) { outputs.append(.commit(text: text)) }

    func replace(_ range: NSRange, with text: String) {
        guard let caret, caret >= range.upperBound else { return }
        let after = caret - range.upperBound
        let kept = read(NSRange(location: range.upperBound, length: after)) ?? ""
        outputs.append(.commit(text: text + kept, deleteBefore: caret - range.location))
    }
}

struct TypingOut {
    static let patience = 6
    static let pause = 0.02

    let id: Int
    let text: String
    let pace: Config
    let mistakes: Bool
    var typist: TypeOut.Typist?
    var begun = false
    var heard = false
    var deaf = false
    var waits = 0
    var caretBack: Int?

    var rest: String { typist?.rest ?? (begun ? String(text.dropFirst()) : text) }

    var firstDelay: Double { TypeOut.delays(for: String(text.prefix(1)), rate: pace.typeOutRate).first ?? 0 }

    mutating func awaitsField() -> Bool {
        guard begun, !heard, !deaf else { return false }
        waits += 1
        deaf = waits > Self.patience
        return !deaf
    }

    func makeTypist(from field: WireTypingField) -> TypeOut.Typist {
        let plan = TypeOut.plan(
            for: String(text.dropFirst()), rate: pace.typeOutRate, varies: pace.typeOutVaries,
            mistakes: mistakes && !deaf && field.caret != nil)
        return TypeOut.Typist(plan, start: field.caret ?? 0)
    }
}

extension ComposerSession {
    func typeOut(_ text: String) -> [Output] {
        let before = typingStops(insertingRest: true)
        let terminal = host.runsWhatIsTyped(self)
        guard !text.isEmpty, isFocused, !leaving, !terminal || !Composer.actsInTerminal(text) else { return before + put(text) }
        let mistakes = host.typingConfig.typeOutMistakes && !terminal && !(host.learnedHabits?.typosOff(in: field.app) ?? false)
        typedOut += 1
        let out = TypingOut(id: typedOut, text: text, pace: host.typingConfig, mistakes: mistakes)
        typingOut = out
        _ = host.shiftHold.clicked()
        typesNext(after: out.firstDelay)
        return before
    }

    func typingStops(insertingRest: Bool) -> [Output] {
        guard var out = typingOut else { return [] }
        typingOut = nil
        let field = WireTypingField(context, after: out.typist)
        let rest = out.typist?.stopping(insertingRest: insertingRest, in: field, waiting: false) ?? (insertingRest ? out.rest : "")
        remembersTypos(out)
        return field.outputs + (rest.isEmpty ? [] : put(rest))
    }

    func typingForgotten() { typingOut = nil }

    func typingOutBeforeKey(_ key: ReadKey) -> (handled: Bool, outputs: [Output]) {
        guard typingOut != nil else { return (false, []) }
        let stops = key.key == .escape
        return (stops, typingStops(insertingRest: !stops))
    }

    private func typesNext(after delay: Double) {
        guard let id = typingOut?.id else { return }
        host.later(delay) { [weak self] in
            self?.whenAlive { [weak self] in
                if let self, typingOut?.id == id { typesOn() }
            }
        }
    }

    private func typesOn() {
        guard var out = typingOut else { return }
        guard isFocused, !field.secure, !host.shiftHold.clicked() else { return send(typingStops(insertingRest: false)) }
        if out.awaitsField() {
            typingOut = out
            return typesNext(after: TypingOut.pause)
        }
        let field = WireTypingField(context, after: out.typist)
        var delay = TypingOut.pause
        if !out.begun {
            out.begun = true
            field.type(String(out.text.prefix(1)))
        } else if out.typist == nil {
            let typist = out.makeTypist(from: field)
            (out.typist, delay) = (typist, typist.nextDelay ?? delay)
        } else if var typist = out.typist {
            let progress = typist.step(in: field)
            out.typist = typist
            if progress == .done { return typedToTheEnd(out) }
            if progress == .typed { delay = typist.nextDelay ?? delay }
        }
        if !field.outputs.isEmpty { (out.heard, out.waits) = (false, 0) }
        typingOut = out
        send(field.outputs)
        typesNext(after: delay)
    }

    private func typedToTheEnd(_ out: TypingOut) {
        typingOut = nil
        remembersTypos(out)
        if let back = out.caretBack { host.perform(.moveCaret(back: back), in: self) }
    }

    private func remembersTypos(_ out: TypingOut) {
        guard let typist = out.typist, typist.fieldFailed, host.learnedHabits?.turnTyposOff(in: field.app) == true else { return }
        log("session \(sid): typing out: the field didn't take a typo's fix (\(typist.failure ?? "")); no typos there again")
    }
}

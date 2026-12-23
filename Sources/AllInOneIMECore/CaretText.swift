import Foundation

struct CaretText: Equatable, Sendable {
    private var typed = ""
    private var startKnown = true
    private var carets: [Int]?
    private var told: String?
    private var clicked = false
    private var wordAfterOurInsert: String?

    var before: String? {
        guard !clicked else { return nil }
        if let word = wordAfterOurInsert, !word.isEmpty { return word }
        return told ?? (runIsKnown ? typed : nil)
    }

    private var runIsKnown: Bool {
        startKnown || (typed.last == " " ? typed.dropLast() : typed[...]).contains(where: \.isWhitespace)
    }

    mutating func saw(text: String?, caret: Int?) -> Bool {
        told = nil
        guard let text, !text.isEmpty || caret == 0 else { return saw(caret: caret) }
        let real = Self.near(text)
        let follows = real.hasSuffix(typed) || !real.isEmpty && typed.hasSuffix(real)
        if !follows { lost() }
        told = real
        if let caret { carets = [caret] }
        return follows
    }

    private mutating func saw(caret: Int?) -> Bool {
        guard let caret else { return true }
        let follows = carets?.contains(caret) ?? (startKnown && typed.utf16.count == caret)
        if !follows { lost() }
        if caret == 0 { startKnown = true }
        carets = [caret]
        return follows
    }

    mutating func put(_ inserted: String) {
        guard !inserted.isEmpty else { return }
        clicked = false
        wordAfterOurInsert = wordAfterOurInsert.map { $0 + inserted }.flatMap { MixedSpacing.isEnglishCandidate($0) ? $0 : nil }
        told = told.map { Self.near($0 + inserted) }
        carets = carets?.map { $0 + inserted.utf16.count }
        let whole = typed + inserted
        typed = Self.near(whole)
        if whole.dropLast(typed.count).contains(where: \.isWhitespace) { startKnown = true }
    }

    mutating func deletedBack() {
        (told, wordAfterOurInsert) = (nil, nil)
        carets = typed.last.flatMap { last in carets?.map { $0 - last.utf16.count } }
        typed = String(typed.dropLast())
    }

    mutating func lineStarted() {
        let next = carets?.map { $0 + 1 } ?? []
        self = CaretText()
        carets = [0] + next
    }

    mutating func lost() {
        let wasClicked = clicked
        self = CaretText()
        (startKnown, clicked) = (false, wasClicked)
    }

    mutating func ourInsertCame() {
        lost()
        wordAfterOurInsert = ""
    }

    mutating func wasClicked() {
        lost()
        clicked = true
    }

    mutating func started(after text: String) {
        self = CaretText()
        typed = Self.near(text)
    }

    mutating func wordEnded() { told = nil }

    private static func near(_ text: String) -> String { String(text.suffix(AutoLanguage.scanned)) }
}

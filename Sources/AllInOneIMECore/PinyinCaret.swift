import Foundation

public enum PinyinCaret {
    static let delimiters: Set<Character> = [" ", "'"]

    public static func letters(before index: Int, in preedit: String) -> Int {
        preedit.prefix(max(index, 0)).filter { !delimiters.contains($0) }.count
    }

    public static func place(_ engine: PinyinEngine, atLetter letter: Int, start: Int = 0) -> Bool {
        let first = engine.snapshot()
        let target = max(letter, start)
        var now = letters(before: first.cursor, in: first.preedit)
        let from = now
        var steps = engine.rawInput.count + 2
        func step(back: Bool) -> (letters: Int, atEnd: Bool) {
            _ = engine.processKey(back ? RimeKey.left : RimeKey.right, mask: 0)
            let state = engine.snapshot()
            return (letters(before: state.cursor, in: state.preedit), state.cursor >= state.preedit.count)
        }
        var atEnd = first.cursor >= first.preedit.count
        while now > target, now > start, steps > 0 {
            steps -= 1
            let next = step(back: true)
            guard next.letters < now else { break }
            if next.letters < target, target - next.letters > now - target { _ = step(back: false); break }
            (now, atEnd) = (next.letters, next.atEnd)
        }
        while now < target, !atEnd, steps > 0 {
            steps -= 1
            let next = step(back: false)
            guard next.letters > now else { break }
            if next.letters > target, next.letters - target > target - now { _ = step(back: true); break }
            (now, atEnd) = (next.letters, next.atEnd)
        }
        let moved = engine.snapshot()
        guard moved.cursor == first.cursor, moved.preedit == first.preedit else { return true }
        guard first.highlighted != 0 || first.pageNumber != 0 else { return now != from }
        if !atEnd { _ = step(back: false); _ = step(back: true) } else if now > start { _ = step(back: true); _ = step(back: false) }
        return true
    }
}

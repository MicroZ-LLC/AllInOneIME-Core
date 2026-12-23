import AllInOneIMETestSupport
@testable import AllInOneIMECore

final class KeepsPicksEngine: PinyinEngine {
    private let words = ["nihao": ["你好", "你"], "hao": ["好", "号"]]
    private var input = "", picked = "", rest = ""
    private var pending: String?
    private var ascii = false

    private var candidates: [String] { rest.isEmpty ? [] : words[rest] ?? [rest] }

    func selectSchema(_ id: String) -> Bool { true }

    func processKey(_ keycode: Int32, mask: Int32) -> Bool {
        if ascii || mask & RimeKey.releaseMask != 0 { return false }
        switch keycode {
        case 0x61...0x7A:
            let letter = Character(Unicode.Scalar(UInt8(keycode)))
            input.append(letter)
            rest.append(letter)
        case RimeKey.space where !input.isEmpty: _ = selectCandidate(onPage: 0)
        case 0x31...0x35 where !input.isEmpty: _ = selectCandidate(onPage: Int(keycode - 0x31))
        case RimeKey.returnKey where !input.isEmpty:
            pending = input
            clearComposition()
        case RimeKey.escape where !input.isEmpty: clearComposition()
        default: return !input.isEmpty
        }
        return true
    }

    func selectCandidate(onPage index: Int) -> Bool {
        guard candidates.indices.contains(index) else { return false }
        let word = candidates[index]
        picked += word
        rest = word == "你" ? "hao" : ""
        if rest.isEmpty { pending = picked; clearComposition() }
        return true
    }

    func takeCommit() -> String? {
        defer { pending = nil }
        return pending
    }

    func snapshot() -> EngineSnapshot {
        let preedit = picked + rest
        return EngineSnapshot(isComposing: !input.isEmpty, preedit: preedit, cursor: preedit.count,
                              candidates: candidates.enumerated().map { EngineCandidate(label: String($0.offset + 1), text: $0.element) },
                              isAsciiMode: ascii)
    }

    func commitComposition() -> String? {
        guard !input.isEmpty else { return nil }
        pending = picked + (candidates.first ?? "")
        clearComposition()
        return takeCommit()
    }

    var rawInput: String { input }
    func clearComposition() { (input, picked, rest) = ("", "", "") }
    func setAsciiMode(_ on: Bool) { ascii = on }
}

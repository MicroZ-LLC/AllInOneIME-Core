import AllInOneIMECore
import Foundation

struct TypingUnsure {
    static let patience = 8

    var push: UInt32
    let start: Int, keysBefore: Int
    let ahead: String
    let shown: String
    let wanted: String
    var isRefused = false
    var reads = 0

    init?(_ out: TypingOut, told: String, in context: WireContext?, then outputs: [Output], keysBefore: Int) {
        guard let push = out.push, let start = out.start(in: context) else { return nil }
        (self.push, self.start, self.keysBefore) = (push, start, keysBefore)
        let typed = (context?.selection?.lowerBound).map { $0 - start } ?? -1
        ahead = typed < 0 ? "" : String(decoding: (context?.before ?? "").utf16.dropLast(typed), as: UTF16.self)
        (shown, wanted) = (Self.applied(outputs, to: out.typed(at: out.beforePush)), Self.applied(outputs, to: told))
    }

    func repair(_ context: WireContext, keys: Int) -> Output? {
        guard shown != wanted, context.comp == nil, let selection = context.selection, selection.isEmpty else { return nil }
        let caret = selection.lowerBound
        let (before, same) = (Array(context.before.utf16), shown.commonPrefix(with: wanted, options: .literal).utf16.count)
        let after = caret - start - shown.utf16.count
        guard after >= 0, before.count >= caret - start - same else { return nil }
        let (typed, since) = (before.dropLast(after), String(decoding: before.suffix(after), as: UTF16.self))
        let expected = (ahead + shown).utf16.suffix(typed.count)
        guard !expected.isEmpty || start == 0 && since.count <= keys - keysBefore, typed.suffix(expected.count).elementsEqual(expected)
        else { return nil }
        return .commit(text: String(decoding: wanted.utf16.dropFirst(same), as: UTF16.self) + since, deleteBefore: caret - start - same)
    }

    private static func applied(_ outputs: [Output], to text: String) -> String {
        outputs.reduce(text) { text, output in
            guard case let .commit(new, before, _, _) = output else { return text }
            return String(decoding: text.utf16.dropLast(before), as: UTF16.self) + new
        }
    }
}

extension ComposerSession {
    func typingUnsureAnswered(_ push: UInt32, ok: Bool) {
        guard typingUnsure?.push == push else { return }
        guard !ok else { return typingUnsure = nil }
        typingUnsure?.isRefused = true
        typingAsksAgain()
    }

    func typingAsksAgain() {
        guard let unsure = typingUnsure, unsure.isRefused, isFocused else { return }
        guard unsure.reads < TypingUnsure.patience else {
            log("session \(sid): typing out: a refused character couldn't be put back")
            return typingUnsure = nil
        }
        typingUnsure?.reads += 1
        askField { [weak self] context in
            if let context { self?.repairsTyping(context) }
        }
    }

    func typingUnsureFocused() {
        guard typingUnsure != nil else { return }
        host.later(0) { [weak self] in self?.whenAlive { [weak self] in self?.typingAsksAgain() } }
    }

    private func repairsTyping(_ context: WireContext) {
        guard var unsure = typingUnsure, unsure.isRefused, let repair = unsure.repair(context, keys: keysTyped) else { return }
        lastPush = nil
        send([repair])
        guard let push = lastPush else { return }
        (unsure.push, unsure.isRefused) = (push, false)
        typingUnsure = unsure
    }
}

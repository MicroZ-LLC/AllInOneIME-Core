import Foundation

extension LearnedStore {
    public static let switchHintsPerApp = 3

    public var keepsAnything: Bool { contents.withLock { $0 != Contents() } }

    func mayHintSwitch(in app: String) -> Bool {
        guard !app.isEmpty, learnsStartingInputs else { return false }
        return contents.withLock { ($0.switchHints[app.lowercased()] ?? 0) < Self.switchHintsPerApp }
    }

    func takeSwitchHint(in app: String) -> Bool {
        guard !app.isEmpty, learnsStartingInputs else { return false }
        let taken = contents.withLock { contents -> Bool in
            let shown = contents.switchHints[app.lowercased()] ?? 0
            guard shown < Self.switchHintsPerApp else { return false }
            contents.switchHints[app.lowercased()] = shown + 1
            return true
        }
        if taken { keepSoon() }
        return taken
    }
}

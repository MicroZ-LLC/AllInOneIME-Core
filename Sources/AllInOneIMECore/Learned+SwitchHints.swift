import Foundation

extension LearnedStore {
    public static let switchHintsPerApp = 3

    func mayHintSwitch(in app: String) -> Bool {
        guard !app.isEmpty, learnsStartingInputs else { return false }
        return contents.withLock { ($0.switchHints[app.lowercased()] ?? 0) < Self.switchHintsPerApp }
    }

    func switchHintShown(in app: String) {
        contents.withLock { $0.switchHints[app.lowercased(), default: 0] += 1 }
        keepSoon()
    }
}

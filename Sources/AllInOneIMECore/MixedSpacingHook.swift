import Foundation

struct MixedSpacingHook {
    var wants: ((String) -> Bool)?
    private(set) var lastPick: String?
    private var commit: (picked: Bool, spaced: Bool)?

    mutating func committed(_ text: String, picked: Bool, spaced: Bool) {
        lastPick = picked ? text : nil
        commit = (picked, spaced)
    }

    mutating func takeCommit() -> (picked: Bool, spaced: Bool)? {
        defer { commit = nil }
        return commit
    }
}

import Foundation

public final class LatinEngine: PinyinEngine {
    public init() {}

    public func processKey(_ keycode: Int32, mask: Int32) -> Bool { false }
    public func takeCommit() -> String? { nil }
    public func snapshot() -> EngineSnapshot { EngineSnapshot(isAsciiMode: true) }
    public func selectCandidate(onPage index: Int) -> Bool { false }
    public func commitComposition() -> String? { nil }
    public var rawInput: String { "" }
    public func clearComposition() {}
    public func setAsciiMode(_ on: Bool) {}
}

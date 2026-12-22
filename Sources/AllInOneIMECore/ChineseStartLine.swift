import Foundation

public struct ChineseStartLine: Equatable, Sendable {
    public enum Pack: Equatable, Sendable { case missing, downloading(Double?), ready, failed(String) }
    public enum Action: Equatable, Sendable { case change, retry }

    public var text: String
    public var action: Action?
    public var choices: [ChineseTyping]
    public var help: String?

    public static func make(_ setup: ChineseSetup, pack: Pack, language: String) -> ChineseStartLine? { nil }
}

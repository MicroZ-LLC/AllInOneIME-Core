import Foundation

extension Autocomplete {
    public typealias MessagesReader = @Sendable (_ stopped: @escaping @Sendable () -> Bool) -> [ChatTranscript.Message]

    public static let messagesRead = 700
    public static let messagesSent = 600
    public static let messagesBudget: TimeInterval = 0.2
    public static let messagesWait: TimeInterval = 0.3

    public static func sendsMessages(_ config: Config) -> Bool {
        config.agentPageContext && Features.frontContext && offersCloud(config.provider)
    }
}

extension Autocomplete.Words {
    public func destinationLines(_ config: Config) -> [String] {
        destination(config).map { [$0] } ?? []
    }
}

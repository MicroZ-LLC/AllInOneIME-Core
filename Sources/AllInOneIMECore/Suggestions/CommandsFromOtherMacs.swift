import Foundation

extension CustomCommand {
    public struct Unconfirmed: Codable, Hashable, Sendable {
        public var name: String
        public var argv: [String]

        public init(name: String, argv: [String]) {
            self.name = name
            self.argv = argv
        }

        func marks(_ command: CustomCommand) -> Bool {
            command.type == .suggestions && command.name.lowercased() == name.lowercased() && command.argv == argv
        }
    }
}

extension Config {
    public func awaitsConfirmation(_ command: CustomCommand) -> Bool {
        unconfirmedCommands.contains { $0.marks(command) }
    }

    func unconfirmed(after before: Config) -> [CustomCommand.Unconfirmed] {
        let confirmed = Set(before.customCommands.filter { $0.type == .suggestions && !before.awaitsConfirmation($0) }.compactMap(\.argv))
        return customCommands.compactMap { command in
            guard command.type == .suggestions, let argv = command.argv, !(argv.first ?? "").isEmpty, !confirmed.contains(argv) else {
                return nil
            }
            return CustomCommand.Unconfirmed(name: command.name, argv: argv)
        }
    }

    func marked(since before: Config) -> [String] {
        let had = Set(before.unconfirmedCommands)
        return unconfirmedCommands.filter { !had.contains($0) }.map(\.name)
    }

    @discardableResult
    public mutating func confirm(_ command: CustomCommand) -> Bool {
        let count = unconfirmedCommands.count
        unconfirmedCommands.removeAll { $0.marks(command) }
        return unconfirmedCommands.count != count
    }

    mutating func forgetUnconfirmed(named names: [String]) {
        let names = Set(names.map { $0.lowercased() })
        unconfirmedCommands.removeAll { names.contains($0.name.lowercased()) }
    }
}

extension UIText {
    public static func fromAnotherMac(_ command: CustomCommand, in t: InterfaceWords = InterfaceWords(language: UIText.language)) -> String
    {
        let program = CustomCommand.commandLine(command.argv ?? [])
        return t.tr("来自另一台 Mac：运行 \(program)", "From another Mac: runs \(program)")
    }

    public static func runsNothingUntilAllowed(in t: InterfaceWords = InterfaceWords(language: UIText.language)) -> String {
        t.tr("在这台 Mac 上允许之前，它什么都不运行。", "It runs nothing on this Mac until you allow it.")
    }
}

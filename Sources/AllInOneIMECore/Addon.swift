import Foundation

public struct Addon: Sendable, Identifiable {
    public let command: Command
    public let category: PluginCategory
    private let noticeText: @Sendable () -> String

    public var id: String { command.name }
    public var notice: String { noticeText() }

    public static let all: [Addon] = [
        Addon(command: .imessage, category: .post) { tr("在这台 Mac 上读取通讯录；由「信息」发送", "Reads Contacts on this Mac; Messages sends it") },
    ]

    public static func named(_ name: String) -> Addon? { all.first { $0.id == name.lowercased() } }

    static let names = Set(all.map(\.id))

    private init(command: Command, category: PluginCategory, notice: @escaping @Sendable () -> String) {
        (self.command, self.category, noticeText) = (command, category, notice)
    }
}

extension Command {
    public var isAddon: Bool { Addon.names.contains(name) && self == Addon.named(name)?.command }

    public static let included: [Command] = builtins.filter { !$0.isAddon }
}

extension Config {
    public func hasAddon(_ name: String) -> Bool { addonCommands?.contains { $0.lowercased() == name.lowercased() } == true }

    public var absentAddons: Set<String> { Addon.names.filter { !hasAddon($0) } }

    public func isBuiltinName(_ name: String) -> Bool { Command.builtinNames.subtracting(absentAddons).contains(name.lowercased()) }

    public mutating func setAddon(_ name: String, installed: Bool) {
        let others = (addonCommands ?? []).filter { $0.lowercased() != name.lowercased() }
        addonCommands = installed ? others + [name.lowercased()] : others
    }

    @discardableResult
    public mutating func keepUsedAddons(_ usage: CommandUsage) -> Bool {
        guard addonCommands == nil else { return false }
        let used = Addon.all.map(\.id).filter { usage.hasUsed($0) || presetCommands[$0] != nil || hiddenFromCommandList.contains($0) }
        guard !used.isEmpty else { return false }
        addonCommands = used
        return true
    }

    @discardableResult
    public static func writeUsedAddons(_ usage: CommandUsage, at url: URL = defaultURL) throws -> Bool {
        let exists = FileManager.default.fileExists(atPath: url.path)
        var config = exists ? try load(from: url) : .default
        guard config.keepUsedAddons(usage), let kept = config.addonCommands else { return false }
        guard exists else {
            try config.write(to: url)
            return true
        }
        try AIConfig.patchingFile(at: url) { file in
            if file["addonCommands"] == nil { file["addonCommands"] = .array(kept.map { .string($0) }) }
        }
        return true
    }
}

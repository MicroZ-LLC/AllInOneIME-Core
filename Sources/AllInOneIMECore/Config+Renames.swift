import Foundation

extension Config {
    public mutating func freeBuiltinNames(taken extensions: [String]) -> [(old: String, new: String)] {
        let builtins = Command.builtinNames.subtracting(absentAddons)
        var taken = builtins.union(extensions.map { $0.lowercased() }).union(customCommands.map { $0.name.lowercased() })
            .union(unreadCustomCommandNames.map { $0.lowercased() })
        var renamed: [(old: String, new: String)] = []
        for index in customCommands.indices {
            let name = customCommands[index].name
            guard builtins.contains(name.lowercased()),
                let new = Self.renameCandidates(for: name).first(where: { !taken.contains($0) })
            else { continue }
            taken.insert(new)
            if let mark = unconfirmedCommands.firstIndex(where: { $0.marks(customCommands[index]) }) {
                unconfirmedCommands[mark].name = new
            }
            customCommands[index].name = new
            renamed.append((name, new))
        }
        return renamed
    }

    @discardableResult
    public static func writeRenames(_ renamed: [(old: String, new: String)], at url: URL) throws -> [(old: String, new: String)] {
        var written: [(old: String, new: String)] = []
        try AIConfig.patchingFile(at: url) { file in
            guard case var .array(commands)? = file["customCommands"] else { return }
            var done = Set<Int>()
            for pair in renamed {
                let found = commands.indices.first { index in
                    guard !done.contains(index), case let .object(fields) = commands[index] else { return false }
                    return fields["name"] == .string(pair.old)
                }
                guard let index = found, case var .object(fields) = commands[index] else { continue }
                let argv = fields["argv"]
                fields["name"] = .string(pair.new)
                commands[index] = .object(fields)
                done.insert(index)
                written.append(pair)
                guard case var .array(marks)? = file["unconfirmedCommands"],
                    let mark = marks.firstIndex(where: { mark in
                        guard case let .object(fields) = mark else { return false }
                        return fields["name"] == .string(pair.old) && fields["argv"] == argv
                    }), case var .object(markFields) = marks[mark]
                else { continue }
                markFields["name"] = .string(pair.new)
                marks[mark] = .object(markFields)
                file["unconfirmedCommands"] = .array(marks)
            }
            file["customCommands"] = .array(commands)
        }
        return written
    }
}

import Foundation

public enum LuaStandIn: String, CaseIterable, Sendable {
    case processor, segmentor, translator, filter

    static let marker = "-- AllInOneIME stand-in"

    var text: String {
        let function: String
        switch self {
        case .processor:
            function = "  -- Every key goes on to the next processor (kNoop).\n  func = function(key, env) return 2 end,"
        case .segmentor:
            function = "  -- The next segmentor goes on.\n  func = function(segmentation, env) return true end,"
        case .translator:
            function = "  -- No candidate.\n  func = function(input, segment, env) end,"
        case .filter:
            function =
                "  -- Every candidate goes on, in its order.\n"
                + "  func = function(input, env)\n    for cand in input:iter() do yield(cand) end\n  end,"
        }
        return """
            \(Self.marker): a Lua \(rawValue) for a module this Chinese language pack has no script for (a pack from before
            -- its 1.1.0). It does nothing; once the pack has the module's own script, that is used instead. AllInOneIME's own.
            local name = ...
            return {
              -- Not kept in Lua's module cache: the module's own script, once there, is loaded at the next deployment.
              init = function(env) package.loaded[name] = nil end,
            \(function)
            }

            """
    }

    static func modules(inSchema schema: String) -> [(module: String, kind: LuaStandIn)] {
        var found: [(module: String, kind: LuaStandIn)] = []
        for line in schema.split(separator: "\n") {
            guard let code = line.split(separator: "#", maxSplits: 1, omittingEmptySubsequences: false).first,
                code.contains("lua_")
            else { continue }
            var rest = code[...]
            while let entry = rest.range(of: "lua_") {
                rest = rest[entry.upperBound...]
                guard let kind = allCases.first(where: { rest.hasPrefix("\($0.rawValue)@*") }) else { continue }
                let after = rest.dropFirst(kind.rawValue.count + 2)
                let name = after.prefix { $0.isASCII && ($0.isLetter || $0.isNumber || "_-.".contains($0)) }
                let end = after.dropFirst(name.count).first
                if isPlain(String(name)), end.map({ " \t\r@\"',]}".contains($0) }) ?? true { found.append((String(name), kind)) }
            }
        }
        return found
    }

    static func isPlain(_ module: String) -> Bool {
        let parts = module.split(separator: ".", omittingEmptySubsequences: false)
        return !parts.isEmpty
            && parts.allSatisfy { !$0.isEmpty && $0.allSatisfy { $0.isASCII && ($0.isLetter || $0.isNumber || $0 == "_" || $0 == "-") } }
    }

    static func paths(of module: String) -> [String] {
        let path = module.replacingOccurrences(of: ".", with: "/")
        return ["\(path).lua", "\(path)/init.lua"]
    }

    static func modules(inSchemasOf folder: URL, user: URL? = nil) -> [String: LuaStandIn] {
        func files(in folder: URL, endingWith suffixes: [String]) -> [URL] {
            let names = (try? FileManager.default.contentsOfDirectory(atPath: folder.path)) ?? []
            return names.sorted().filter { name in suffixes.contains { name.hasSuffix($0) } }.map { folder.appendingPathComponent($0) }
        }
        let named =
            files(in: folder, endingWith: [".schema.yaml"])
            + (user.map { files(in: $0, endingWith: [".schema.yaml", ".custom.yaml"]) } ?? [])
        var modules: [String: LuaStandIn] = [:]
        for file in named {
            guard let data = try? Data(contentsOf: file) else { continue }
            for (module, kind) in Self.modules(inSchema: String(decoding: data, as: UTF8.self)) where modules[module] == nil {
                modules[module] = kind
            }
        }
        return modules
    }

    static func isStandIn(_ url: URL) -> Bool {
        guard let attributes = try? FileManager.default.attributesOfItem(atPath: url.path),
            attributes[.type] as? FileAttributeType == .typeRegular,
            let handle = try? FileHandle(forReadingFrom: url)
        else { return false }
        defer { try? handle.close() }
        let marker = Data(marker.utf8)
        return (try? handle.read(upToCount: marker.count)) == marker
    }
}

extension LanguagePackStore {
    func placeStandIns(_ modules: [String: LuaStandIn], in lua: URL) throws {
        let fm = FileManager.default
        var wanted = Set<String>()
        for (module, kind) in modules.sorted(by: { $0.key < $1.key }) {
            let paths = LuaStandIn.paths(of: module)
            let provided = paths.contains { path in
                let url = lua.appendingPathComponent(path)
                return fm.fileExists(atPath: url.path) && !LuaStandIn.isStandIn(url)
            }
            guard !provided, let path = paths.first else { continue }
            wanted.insert(path)
            try Self.placeStandIn(kind, at: lua.appendingPathComponent(path))
        }
        for path in Self.standIns(in: lua) where !wanted.contains(path) {
            guard try Self.removeIfStill(lua.appendingPathComponent(path), LuaStandIn.isStandIn) else { continue }
            var folder = (path as NSString).deletingLastPathComponent
            while !folder.isEmpty, Self.isEmptyFolder(lua.appendingPathComponent(folder)),
                try Self.removeIfStill(lua.appendingPathComponent(folder), Self.isEmptyFolder)
            {
                folder = (folder as NSString).deletingLastPathComponent
            }
        }
    }

    static func placeStandIn(_ kind: LuaStandIn, at file: URL) throws {
        let fm = FileManager.default
        let text = Data(kind.text.utf8)
        if (try? Data(contentsOf: file)) == text { return }
        if (try? fm.attributesOfItem(atPath: file.path)) != nil { _ = try removeIfStill(file, LuaStandIn.isStandIn) }
        try fm.createDirectory(at: file.deletingLastPathComponent(), withIntermediateDirectories: true)
        try writeUnlessSomethingIsThere(text, to: file)
    }

    private static func writeUnlessSomethingIsThere(_ text: Data, to file: URL) throws {
        do {
            try text.write(to: file, options: .withoutOverwriting)
        } catch let error as CocoaError where error.code == .fileWriteFileExists {
            return
        }
    }

    static func removeIfStill(_ url: URL, _ isOurs: (URL) -> Bool) throws -> Bool {
        let files = Platform.current.files
        let aside = url.deletingLastPathComponent().appendingPathComponent(".\(url.lastPathComponent).standin-\(UUID().uuidString)")
        try files.swap(url, into: aside, exists: false)
        guard isOurs(aside) else {
            try files.swap(aside, into: url, exists: false)
            return false
        }
        try FileManager.default.removeItem(at: aside)
        return true
    }

    static func isEmptyFolder(_ url: URL) -> Bool {
        let fm = FileManager.default
        return (try? fm.attributesOfItem(atPath: url.path))?[.type] as? FileAttributeType == .typeDirectory
            && (try? fm.contentsOfDirectory(atPath: url.path))?.isEmpty == true
    }

    static func standIns(in lua: URL) -> [String] {
        let fm = FileManager.default
        let largest = LuaStandIn.allCases.map { $0.text.utf8.count }.max() ?? 0
        guard let walker = fm.enumerator(atPath: lua.path) else { return [] }
        var found: [String] = []
        for case let path as String in walker where path.hasSuffix(".lua") {
            let url = lua.appendingPathComponent(path)
            guard let size = (try? fm.attributesOfItem(atPath: url.path))?[.size] as? NSNumber, size.intValue <= largest,
                LuaStandIn.isStandIn(url)
            else { continue }
            found.append(path)
        }
        return found.sorted()
    }
}

import Foundation

extension LanguagePack {
    public var mayHaveLua: Bool { self == .chinesePinyin }
}

extension LanguagePackStore {
    public static let luaFolder = "lua"

    public static let appLua = ["\(ShapeCode.luaFilter).lua", "\(RemovedCandidates.luaFilter).lua"]

    static let luaLicense = "LICENSE"

    public static func isLuaData(_ url: URL) -> Bool {
        let kind = url.pathExtension.lowercased()
        return !kind.isEmpty && !codeExtensions.contains(kind) && !isCompiledLua(url)
    }

    static func isTop(_ url: URL, of folder: URL) -> Bool {
        let parent = url.deletingLastPathComponent()
        return parent.standardizedFileURL.path == folder.standardizedFileURL.path
            || parent.resolvingSymlinksInPath().path == folder.resolvingSymlinksInPath().path
    }

    static func validateLua(_ lua: URL) throws {
        let fm = FileManager.default
        let keys: [URLResourceKey] = [.isRegularFileKey, .isDirectoryKey, .isSymbolicLinkKey, .isExecutableKey]
        guard let walker = fm.enumerator(at: lua, includingPropertiesForKeys: keys) else {
            throw LanguagePackError.invalidContent("unreadable (\(luaFolder)/)")
        }
        for case let url as URL in walker {
            let values = try url.resourceValues(forKeys: Set(keys))
            let name = url.lastPathComponent
            if values.isSymbolicLink == true { throw LanguagePackError.invalidContent("it has a link (\(luaFolder)/…/\(name))") }
            if values.isDirectory == true {
                guard !codeExtensions.contains(url.pathExtension.lowercased()) else {
                    throw LanguagePackError.invalidContent("it has code (\(luaFolder)/…/\(name))")
                }
                continue
            }
            guard values.isRegularFile == true else {
                throw LanguagePackError.invalidContent("it has a special file (\(luaFolder)/…/\(name))")
            }
            let script = url.pathExtension == "lua" && !isCompiledLua(url)
            guard script || ((name == luaLicense || isLuaData(url)) && isTop(url, of: lua)) else {
                throw LanguagePackError.invalidContent("\(luaFolder)/ holds only Lua scripts and data files (\(name))")
            }
            if values.isExecutable == true { try fm.setAttributes([.posixPermissions: 0o644], ofItemAtPath: url.path) }
        }
    }

    private static func isCompiledLua(_ url: URL) -> Bool {
        guard let handle = try? FileHandle(forReadingFrom: url) else { return true }
        defer { try? handle.close() }
        return (try? handle.read(upToCount: 1))?.first == 0x1B
    }

    public func linkCode(_ pack: LanguagePack, from code: URL?, userDir: URL? = nil) throws {
        let fm = FileManager.default
        let lua = folder(pack).appendingPathComponent(Self.luaFolder, isDirectory: true)
        if (try? fm.destinationOfSymbolicLink(atPath: lua.path)) != nil { try fm.removeItem(at: lua) }
        let wanted = Self.appLua.compactMap { name in
            code.map { $0.appendingPathComponent(name) }.flatMap { fm.fileExists(atPath: $0.path) ? (name, $0) : nil }
        }
        let modules = LuaStandIn.modules(inSchemasOf: folder(pack), user: userDir)
        var folder: ObjCBool = false
        if !fm.fileExists(atPath: lua.path, isDirectory: &folder) {
            guard !wanted.isEmpty || !modules.isEmpty else { return }
            try fm.createDirectory(at: lua, withIntermediateDirectories: true)
        } else if !folder.boolValue {
            return
        }
        for name in try fm.contentsOfDirectory(atPath: lua.path) where !wanted.contains(where: { $0.0 == name }) {
            let item = lua.appendingPathComponent(name)
            if (try? fm.destinationOfSymbolicLink(atPath: item.path)) != nil { try fm.removeItem(at: item) }
        }
        for (name, source) in wanted {
            let link = lua.appendingPathComponent(name)
            if let current = try? fm.destinationOfSymbolicLink(atPath: link.path) {
                if (CorePaths.isSeparator("\\") ? current.replacingOccurrences(of: "\\", with: "/") : current) == source.path { continue }
                try fm.removeItem(at: link)
            } else if (try? fm.attributesOfItem(atPath: link.path)) != nil {
                continue
            }
            try fm.createSymbolicLink(at: link, withDestinationURL: source)
        }
        try placeStandIns(modules, in: lua)
        if Self.isEmptyFolder(lua) { _ = try Self.removeIfStill(lua, Self.isEmptyFolder) }
    }
}

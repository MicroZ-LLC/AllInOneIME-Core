import AllInOneIMECore
import Foundation
#if os(Windows)
import WinSDK
#endif

extension RimeService {
    static func prepareUserFolder(sharedDataDir: URL, userDataDir: URL, logDir: URL?, openCCDir: URL?) throws {
        let fm = FileManager.default
        try fm.createDirectory(at: userDataDir, withIntermediateDirectories: true)
        supplyLuaData(sharedDataDir: sharedDataDir, userDataDir: userDataDir)
        if let openCCDir { supplyOpenCC(from: openCCDir, userDataDir: userDataDir) }
        if let logDir { try fm.createDirectory(at: logDir, withIntermediateDirectories: true) }
        let patch = "default.custom.yaml"
        let userPatch = userDataDir.appendingPathComponent(patch)
        let sharedPatch = sharedDataDir.appendingPathComponent(patch)
        guard !fm.fileExists(atPath: userPatch.path), fm.fileExists(atPath: sharedPatch.path) else { return }
        do {
            try fm.copyItem(at: sharedPatch, to: userPatch)
        } catch let error as CocoaError where error.code == .fileWriteFileExists {
            log.notice("default.custom.yaml was copied into the Rime user folder meanwhile")
        }
    }

    static func supplyLuaData(sharedDataDir: URL, userDataDir: URL) {
        supplyLunarDatabase(sharedDataDir: sharedDataDir, userDataDir: userDataDir)
        for name in luaDataFiles(sharedDataDir: sharedDataDir) where name != LunarCopy.database {
            do {
                try prepareLuaData(name, sharedDataDir: sharedDataDir, userDataDir: userDataDir)
            } catch {
                log.error("lua/\(name) not copied into the Rime user folder: \(type(of: error)), \(private: error.localizedDescription)")
            }
        }
    }

    static func luaDataFiles(sharedDataDir: URL) -> [String] {
        let lua = sharedDataDir.appendingPathComponent(LanguagePackStore.luaFolder, isDirectory: true)
        let names = (try? FileManager.default.contentsOfDirectory(atPath: lua.path)) ?? []
        return names.sorted().filter { name in
            !name.hasPrefix(".") && !name.lowercased().hasSuffix(LunarCopy.recordSuffix)
                && LanguagePackStore.isLuaData(lua.appendingPathComponent(name))
        }
    }

    static func supplyLunarDatabase(sharedDataDir: URL, userDataDir: URL) {
        do {
            try prepareLunarDatabase(sharedDataDir: sharedDataDir, userDataDir: userDataDir)
        } catch {
            log.error(
                "lunar date database not copied into the Rime user folder: \(type(of: error)), \(private: error.localizedDescription)")
        }
    }

    static func prepareLunarDatabase(sharedDataDir: URL, userDataDir: URL) throws {
        try prepareLuaData(LunarCopy.database, sharedDataDir: sharedDataDir, userDataDir: userDataDir)
    }

    static func prepareLuaData(_ name: String, sharedDataDir: URL, userDataDir: URL) throws {
        let path = "\(LanguagePackStore.luaFolder)/\(name)"
        let source = sharedDataDir.appendingPathComponent(path).resolvingSymlinksInPath()
        let destination = userDataDir.appendingPathComponent(path)
        let record = userDataDir.appendingPathComponent(path + LunarCopy.recordSuffix)
        let copied = (try? Data(contentsOf: record)).flatMap { try? JSONDecoder().decode(LunarCopy.self, from: $0) }
        let now = try prepareCopy(of: source, to: destination, recorded: copied)
        if let now, now != copied { try JSONEncoder().encode(now).write(to: record, options: .atomic) }
    }

    static func prepareCopy(of source: URL, to destination: URL, recorded copied: LunarCopy?) throws -> LunarCopy? {
        let fm = FileManager.default
        guard let shared = LunarCopy.Stamp(source, type: .typeRegular) else { return copied }
        if (try? fm.attributesOfItem(atPath: destination.path)) != nil {
            let present = LunarCopy.Stamp(destination, type: .typeRegular)
            if let copied, present == copied.copy {
                guard copied.source != shared else { return copied }
            } else if let present, present.size == shared.size, try Data(contentsOf: destination) == Data(contentsOf: source) {
                return LunarCopy(source: shared, copy: present)
            } else {
                return copied
            }
        }
        try fm.createDirectory(at: destination.deletingLastPathComponent(), withIntermediateDirectories: true)
        try Data(contentsOf: source).write(to: destination, options: .atomic)
        guard let copy = LunarCopy.Stamp(destination, type: .typeRegular) else {
            throw CocoaError(.fileWriteUnknown, userInfo: [NSFilePathErrorKey: destination.path])
        }
        return LunarCopy(source: shared, copy: copy)
    }

    static func supplyOpenCC(from bundled: URL, userDataDir: URL) {
        do {
            try prepareOpenCC(from: bundled, userDataDir: userDataDir)
        } catch {
            log.error("OpenCC data not copied into the Rime user folder: \(type(of: error)), \(private: error.localizedDescription)")
        }
    }

    static func prepareOpenCC(from bundled: URL, userDataDir: URL) throws {
        let folder = userDataDir.appendingPathComponent("opencc", isDirectory: true)
        let record = folder.appendingPathComponent(openCCRecord)
        let copied = (try? Data(contentsOf: record)).flatMap { try? JSONDecoder().decode(OpenCCCopies.self, from: $0) } ?? [:]
        var copies = copied, failure: Error?
        for name in ChineseCharacters.openCCFiles {
            do {
                copies[name] = try prepareCopy(
                    of: bundled.appendingPathComponent(name).resolvingSymlinksInPath(),
                    to: folder.appendingPathComponent(name), recorded: copied[name])
            } catch {
                failure = failure ?? error
            }
        }
        if copies != copied { try JSONEncoder().encode(copies).write(to: record, options: .atomic) }
        if let failure { throw failure }
    }

    typealias OpenCCCopies = [String: LunarCopy]
    static let openCCRecord = "opencc.allinoneime.json"

    public static func providedOpenCC(userDataDir: URL, for characters: ChineseCharacters) -> Date? {
        let folder = userDataDir.appendingPathComponent("opencc", isDirectory: true)
        guard !characters.openCCData.isEmpty, let data = try? Data(contentsOf: folder.appendingPathComponent(openCCRecord)),
            let copied = try? JSONDecoder().decode(OpenCCCopies.self, from: data)
        else { return nil }
        var newest = -Double.infinity
        for name in characters.openCCData {
            guard let copy = copied[name]?.copy, LunarCopy.Stamp(folder.appendingPathComponent(name), type: .typeRegular) == copy
            else { return nil }
            newest = max(newest, copy.modified)
        }
        return Date(timeIntervalSince1970: newest)
    }
}

extension RimeService {
    struct Started {
        let sharedDataDir: URL
        let userDataDir: URL
        let openCCDir: URL?
        let englishLoad: EnglishLoad
    }
}

extension RimeService {
    public var userDataSyncDir: URL? {
        guard isStarted else { return nil }
        var buffer = [CChar](repeating: 0, count: 4096)
        api.pointee.get_user_data_sync_dir(&buffer, buffer.count)
        let path = Self.string(ofPath: buffer)
        return path.isEmpty ? nil : URL(fileURLWithPath: path)
    }

    static func string(ofPath buffer: [CChar]) -> String {
        #if os(Windows)
        let codePage = UINT(AreFileApisANSI() ? CP_ACP : CP_OEMCP)
        return buffer.withUnsafeBufferPointer { bytes -> String in
            let count = MultiByteToWideChar(codePage, 0, bytes.baseAddress, -1, nil, 0)
            guard count > 0 else { return "" }
            var wide = [WCHAR](repeating: 0, count: Int(count))
            _ = MultiByteToWideChar(codePage, 0, bytes.baseAddress, -1, &wide, count)
            return String(decodingCString: wide, as: UTF16.self)
        }
        #else
        return String(cString: buffer)
        #endif
    }
}
